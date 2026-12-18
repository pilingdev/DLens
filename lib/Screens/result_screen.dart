import 'dart:io';
import 'package:DengueLens/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../models/prediction_result.dart';
import '../models/scan_record.dart';
import '../providers/history_provider.dart';
import '../services/connectivity_service.dart';
import '../services/location_service.dart';
import '../services/sighting_upload_service.dart';
import '../services/upload_queue_service.dart';
import '../utils/constants.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'symptom_questionnaire_screen.dart';

class ResultScreen extends ConsumerStatefulWidget {
  final String result; // "positive" or "negative"
  final double confidence; // 0.0 to 1.0
  final String sampleType; // e.g., "Blood Sample"
  final String mosquitoType; // e.g., "Aedes aegypti"
  final DateTime testDate;
  final File? imagePath; // User uploaded image
  final Rect? boundingBox;
  final List<Detection>? detections;
  final Size? imageSize;
  final int? savedDetectionCount;

  /// Prefetched GPS position at capture time.
  final Position? capturedPosition;

  /// When true, the "Record Result" button is hidden (opened from history).
  final bool isFromHistory;

  /// Derived scan outcome from shared [AppConstants] thresholds.
  final ScanOutcome? scanOutcome;

  /// Whether the photo came from the camera or gallery.
  final ScanSource source;

  /// True when no detection met the main confidence threshold, but a mosquito
  /// class anchor fell inside the uncertain band.
  final bool hasUncertainDetection;

  /// Highest borderline confidence score when [hasUncertainDetection] is true.
  final double? maxUncertainConfidence;

  /// Top predicted mosquito label when the scan outcome is uncertain.
  final String? uncertainLabel;

  /// Whether sharing to the community map is allowed (true for live camera
  /// captures, false for gallery uploads to prevent stale/misplaced pins).
  final bool allowSharing;

  /// Whether the caller handles popping with `true` to reopen the camera or
  /// gallery picker when an uncertain scan is retried.
  final bool canRetry;

  const ResultScreen({
    super.key,
    this.result = "negative",
    this.confidence = 0.0,
    required this.sampleType,
    required this.mosquitoType,
    required this.testDate,
    this.imagePath,
    this.boundingBox,
    this.detections,
    this.imageSize,
    this.savedDetectionCount,
    this.capturedPosition,
    this.isFromHistory = false,
    this.scanOutcome,
    this.source = ScanSource.camera,
    this.hasUncertainDetection = false,
    this.maxUncertainConfidence,
    this.uncertainLabel,
    this.allowSharing = true,
    this.canRetry = false,
  });

  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  static const Color _blue = Color(0xFF3498DB);
  static const Color _highRiskColor = Color(0xFFC62828);
  static const Color _moderateRiskColor = Color(0xFFF57F17);
  static const Color _uncertainColor = Color(0xFFB26A00);
  static const Color _neutralColor = Color(0xFF455A64);

  // Duplicate-prevention & loading flags
  bool _isRecorded = false;
  bool _isQueued = false;
  bool _isRecording = false;
  bool _isSharing = false;

  static const int _maxScans = 12;

  // Prefetched GPS position at screen entry/capture time
  Position? _capturedPosition;

  String _normalizedDetectionLabel(String rawType) {
    final lower = rawType.toLowerCase();
    if (lower.contains('aegypti')) return 'aegypti';
    if (lower.contains('albopictus')) return 'albopictus';
    if (lower.contains('culex')) return 'culex';
    if (lower.contains('anopheles')) return 'anopheles';
    if (lower.contains('non-mosquito')) return 'non-mosquito';
    return rawType;
  }

  bool get _isGallery => widget.source == ScanSource.gallery;

  /// True when the scan is an uncertain borderline detection based on
  /// [widget.scanOutcome], [widget.hasUncertainDetection], or the shared
  /// [AppConstants] thresholds when neither is supplied explicitly.
  bool get _isUncertain {
    if (widget.scanOutcome != null) {
      return widget.scanOutcome == ScanOutcome.uncertain;
    }
    if (widget.detections != null && widget.detections!.isNotEmpty) {
      return false;
    }
    if (widget.hasUncertainDetection) return true;
    return widget.confidence >= AppConstants.uncertainConfidenceThreshold &&
        widget.confidence < AppConstants.defaultConfidenceThreshold &&
        ScanRecord.isMosquitoLabel(widget.mosquitoType);
  }

  double get _effectiveUncertainConfidence =>
      widget.maxUncertainConfidence ?? widget.confidence;

  String get _resolvedUncertainLabel {
    final candidate = widget.uncertainLabel?.trim() ?? '';
    if (candidate.isNotEmpty && ScanRecord.isMosquitoLabel(candidate)) {
      return candidate;
    }
    if (ScanRecord.isMosquitoLabel(widget.mosquitoType)) {
      return widget.mosquitoType;
    }
    return 'Unknown';
  }

  String _uncertainBannerText(AppLocalizations loc) => _isGallery
      ? loc.uncertainDetectionBannerGallery
      : loc.uncertainDetectionBanner;

  String _uncertainDescText(AppLocalizations loc) {
    final pct = (_effectiveUncertainConfidence * 100).toStringAsFixed(0);
    return _isGallery
        ? loc.uncertainDetectionDescGallery(pct)
        : loc.uncertainDetectionDesc(pct);
  }

  List<Detection> get _overlayDetections {
    if (_isUncertain) return const [];
    if (widget.detections != null && widget.detections!.isNotEmpty) {
      return widget.detections!;
    }
    if (widget.mosquitoType.isNotEmpty) {
      final label = _normalizedDetectionLabel(widget.mosquitoType);
      if (label != 'unknown' &&
          !label.toLowerCase().contains('no mosquito') &&
          label != 'none' &&
          label != 'non-mosquito') {
        return [
          Detection(
            label: label,
            confidence: widget.confidence,
            boundingBox: widget.boundingBox ?? Rect.zero,
          ),
        ];
      }
    }
    return const [];
  }

  /// True if any of the detections is a dengue vector.
  bool get _hasAnyDengueVector =>
      _overlayDetections.any((d) => d.isDengueVector);

  /// Saves the scan result to local history (Hive) only.
  void _recordResult() async {
    if (_isRecorded || _isRecording) return;
    setState(() => _isRecording = true);

    try {
      // 1. Reuse GPS only for camera scans when already captured (never attach
      //    the current device location to gallery photos or prompt on save).
      final pos = _isGallery ? null : _capturedPosition;
      final locString = pos != null
          ? LocationService().toLocationString(pos)
          : null;

      // 2. Save locally only; HistoryService copies the image into the app's
      //    documents directory and HistoryNotifier keeps UI state in sync.
      final ScanRecord record;
      if (_isUncertain) {
        record = ScanRecord(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          mosquitoType: _resolvedUncertainLabel,
          result: _isGallery
              ? 'Uncertain - choose a closer photo'
              : 'Uncertain - retake photo',
          isPositive: false,
          confidence: _effectiveUncertainConfidence,
          date: widget.testDate,
          imageFile: widget.imagePath,
          location: locString,
          detectionCount: 0,
          detections: const [],
          imageWidth: widget.imageSize?.width,
          imageHeight: widget.imageSize?.height,
          outcome: ScanOutcome.uncertain,
          source: widget.source,
        );
      } else {
        final normalized = widget.result.toLowerCase();
        final isPositive = normalized == 'positive' || _hasAnyDengueVector;
        final derivedOutcome =
            widget.scanOutcome ??
            (_overlayDetections.isNotEmpty
                ? ScanOutcome.detected
                : ScanOutcome.noDetection);
        record = ScanRecord(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          mosquitoType: widget.mosquitoType,
          result: isPositive ? 'Dengue vector' : 'Not a dengue vector',
          isPositive: isPositive,
          confidence: widget.confidence,
          date: widget.testDate,
          imageFile: widget.imagePath,
          location: locString,
          detectionCount:
              widget.savedDetectionCount ?? (widget.detections?.length ?? 1),
          detections: widget.detections,
          imageWidth: widget.imageSize?.width,
          imageHeight: widget.imageSize?.height,
          outcome: derivedOutcome,
          source: widget.source,
        );
      }

      await ref.read(historyProvider.notifier).addRecord(record);

      if (mounted) {
        setState(() => _isRecorded = true);
        final loc = AppLocalizations.of(context)!;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(loc.resultSavedToHistory),
            backgroundColor: const Color(0xFF2ECC71),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isRecording = false);
    }
  }

  /// Uploads the dengue vector sighting to Firestore (shared on the map).
  void _shareResult() async {
    if (_isQueued || _isSharing || !widget.allowSharing || _isGallery) return;
    setState(() => _isSharing = true);

    try {
      // 1. Check internet connectivity
      final hasInternet = await ConnectivityService().hasInternetAccess();
      if (!hasInternet) {
        if (mounted) _showNoInternetDialog();
        return;
      }

      // 2. Get GPS only when the user explicitly chooses to share.
      final locResult = _capturedPosition != null
          ? LocationResult(LocationStatus.ok, _capturedPosition)
          : await LocationService().getCurrentPositionWithStatus();
      final pos = locResult.position;
      if (locResult.status != LocationStatus.ok || pos == null) {
        if (mounted) {
          _showLocationError(locResult.status);
        }
        return;
      }
      _capturedPosition = pos;

      // 3. Upload to Firestore (coordinates are snapped to a ~50 m grid inside
      //    UploadQueueService before storing or transmitting).
      final dengueVectors = _overlayDetections
          .where((d) => d.isDengueVector)
          .toList();
      if (dengueVectors.isEmpty) {
        return;
      }
      dengueVectors.sort((a, b) => b.confidence.compareTo(a.confidence));
      final primaryVector = dengueVectors.first;
      final species = primaryVector.label
          .toLowerCase(); // 'aegypti' | 'albopictus'
      final result = await SightingUploadService().upload(
        species: species,
        lat: pos.latitude,
        lng: pos.longitude,
        confidence: primaryVector.confidence,
        timestamp: widget.testDate,
      );

      if (mounted) {
        final loc = AppLocalizations.of(context)!;
        late String message;
        late Color backgroundColor;
        switch (result) {
          case EnqueueResult.success:
            setState(() => _isQueued = true);
            message = loc.sightingQueuedForUpload;
            backgroundColor = const Color(0xFF2ECC71);
          case EnqueueResult.duplicate:
            setState(() => _isQueued = true);
            message = loc.sightingAlreadyQueued;
            backgroundColor = const Color(0xFF3498DB);
          case EnqueueResult.rateLimited:
            message = loc.dailyUploadLimitReached;
            backgroundColor = const Color(0xFFE67E22);
          case EnqueueResult.failure:
            message = loc.sightingQueueFailed;
            backgroundColor = const Color(0xFFE74C3C);
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: backgroundColor),
        );
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  void _showLocationError(LocationStatus status) {
    final loc = AppLocalizations.of(context)!;
    final String message;
    SnackBarAction? action;
    switch (status) {
      case LocationStatus.serviceDisabled:
        message = loc.locationServiceDisabled;
        action = SnackBarAction(
          label: loc.openSettings,
          textColor: Colors.white,
          onPressed: () => LocationService().openLocationSettings(),
        );
      case LocationStatus.permissionDeniedForever:
        message = loc.locationPermissionDeniedForever;
        action = SnackBarAction(
          label: loc.openSettings,
          textColor: Colors.white,
          onPressed: () => LocationService().openAppSettings(),
        );
      case LocationStatus.permissionDenied:
        message = loc.locationPermissionDenied;
      case LocationStatus.unavailable:
      case LocationStatus.ok:
        message = loc.unableToGetLocation;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFE74C3C),
        action: action,
      ),
    );
  }

  /// Shows a dialog informing the user there is no internet connection.
  void _showNoInternetDialog() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        final loc = AppLocalizations.of(context)!;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.wifi_off_rounded, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.noInternetConnection,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
          content: Text(
            loc.noInternetDesc,
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                loc.ok,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _capturedPosition = _isGallery ? null : widget.capturedPosition;
    // Show contextual prompt on fresh scans (suppress when opened from history).
    if (!widget.isFromHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_hasAnyDengueVector) {
          _showBittenBottomSheet();
        } else if (_isUncertain) {
          _showUncertainPrompt();
        } else if (_overlayDetections.isEmpty) {
          _showNoMosquitoPrompt();
        }
      });
    }
  }

  void _showUncertainPrompt() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        final loc = AppLocalizations.of(context)!;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.help_outline_rounded, color: _uncertainColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _uncertainBannerText(loc),
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
          content: Text(
            _uncertainDescText(loc),
            style: const TextStyle(fontSize: 14, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                loc.ok,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  void _showNoMosquitoPrompt() {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        final loc = AppLocalizations.of(context)!;
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.info_outline, color: Colors.blue.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.noMosquitoDetected,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
          content: Text(
            loc.noMosquitoDetectedDesc,
            style: const TextStyle(fontSize: 14),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                loc.ok,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildImageFile({required BoxFit fit, int? cacheWidth}) {
    return Image.file(
      widget.imagePath!,
      fit: fit,
      cacheWidth: cacheWidth,
      errorBuilder: (_, _, _) => Container(
        color: Colors.grey.shade200,
        alignment: Alignment.center,
        child: Icon(
          Icons.broken_image_outlined,
          size: 64,
          color: Colors.grey.shade400,
        ),
      ),
    );
  }

  Widget _buildImageWithOverlay(Color resultColor) {
    final overlay = _overlayDetections;
    final imageSize = widget.imageSize;

    if (imageSize == null || overlay.isEmpty) {
      return AspectRatio(
        aspectRatio: imageSize != null && imageSize.height > 0
            ? imageSize.width / imageSize.height
            : 4 / 3,
        child: _buildImageFile(fit: BoxFit.contain, cacheWidth: 1440),
      );
    }

    return AspectRatio(
      aspectRatio: imageSize.width / imageSize.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildImageFile(fit: BoxFit.cover, cacheWidth: 1440),
          CustomPaint(
            painter: DetectionOverlayPainter(
              detections: overlay,
              originalImageSize: imageSize,
              color: resultColor,
            ),
            child: const SizedBox.expand(),
          ),
        ],
      ),
    );
  }

  void _showBittenBottomSheet() {
    // Find the highest-confidence dengue vector for the bottom sheet message
    final vectors = _overlayDetections.where((d) => d.isDengueVector).toList();
    vectors.sort((a, b) => b.confidence.compareTo(a.confidence));
    final primaryVector = vectors.isNotEmpty
        ? vectors.first.displayName
        : widget.mosquitoType;

    showModalBottomSheet(
      context: context,
      isDismissible: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.pest_control,
                    color: Colors.orange.shade700,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context)!.wereBitten,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                AppLocalizations.of(context)!.bitenDesc(primaryVector),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: Text(
                        AppLocalizations.of(context)!.no,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SymptomQuestionnaireScreen(
                              mosquitoType: primaryVector,
                              skipBittenQuestion: true,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.health_and_safety, size: 18),
                      label: Text(
                        AppLocalizations.of(context)!.yesCheckSymptoms,
                      ),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        backgroundColor: const Color(0xFFE74C3C),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// Builds the overall risk banner shown at the very top of the results section.
  Widget _buildOverallBanner() {
    final loc = AppLocalizations.of(context)!;
    final detections = _overlayDetections;
    final hasAegypti = detections.any((d) => d.riskLevel == 'high');
    final hasAlbopictus = detections.any((d) => d.riskLevel == 'moderate');

    // Determine banner color and icon (neutral slate — never a green "safe"
    // checkmark — for non-dengue species or zero detections).
    final Color color = hasAegypti
        ? _highRiskColor
        : hasAlbopictus
        ? _moderateRiskColor
        : _isUncertain
        ? _uncertainColor
        : _neutralColor;
    final IconData icon = hasAegypti
        ? Icons.warning_rounded
        : hasAlbopictus
        ? Icons.info_rounded
        : _isUncertain
        ? Icons.help_outline_rounded
        : Icons.info_outline_rounded;

    // If detections list is empty but a mosquito was identified via mosquitoType
    // (e.g. Culex passed as a string), treat it as 1 detected mosquito.
    final mt = widget.mosquitoType.toLowerCase();
    final hasNamedMosquito =
        mt.isNotEmpty && mt != 'unknown' && mt != 'no mosquito' && mt != 'none';
    final count = _isUncertain
        ? 0
        : (widget.savedDetectionCount ??
              (detections.isNotEmpty
                  ? detections.length
                  : (hasNamedMosquito ? 1 : 0)));
    final countLabel = count == 1
        ? loc.mosquitoDetected
        : loc.mosquitoesDetected(count);
    final riskLabel = hasAegypti
        ? loc.highRiskBanner
        : hasAlbopictus
        ? loc.moderateRiskBanner
        : _isUncertain
        ? _uncertainBannerText(loc)
        : count > 0
        ? loc.notADengueVector
        : loc.noMosquitoDetected;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.12),
            color.withValues(alpha: 0.04),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      child: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.18),
            ),
            padding: const EdgeInsets.all(20),
            child: Icon(icon, size: 60, color: color),
          ),
          const SizedBox(height: 16),
          Text(
            riskLabel,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: color,
            ),
            textAlign: TextAlign.center,
          ),
          if (count > 0) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: color.withValues(alpha: 0.3)),
              ),
              child: Text(
                countLabel,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Builds an individual detection card for a single [Detection].
  Widget _buildDetectionCard(Detection detection, int index) {
    final loc = AppLocalizations.of(context)!;
    final risk = detection.riskLevel; // 'high', 'moderate', or 'none'
    final Color color = risk == 'high'
        ? _highRiskColor
        : risk == 'moderate'
        ? _moderateRiskColor
        : _neutralColor;
    final String riskBadge = risk == 'high'
        ? loc.highRisk
        : risk == 'moderate'
        ? loc.moderateRisk
        : loc.notAVector;
    final String subLabel = risk == 'high'
        ? loc.dengueVectorHighRisk
        : risk == 'moderate'
        ? loc.dengueVectorModerateRisk
        : loc.notADengueVector;
    final confidencePct = (detection.confidence * 100).toStringAsFixed(1);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.3), width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // Colored circle with index number
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.15),
              ),
              child: Center(
                child: Text(
                  '#$index',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            // Name & risk label
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    detection.displayName,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subLabel,
                    style: TextStyle(
                      fontSize: 13,
                      color: color.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
            // Risk + confidence badge column
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    riskBadge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: color,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    '$confidencePct%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Builds the recommendation text based on all detections.
  String _buildRecommendationText(AppLocalizations loc) {
    final detections = _overlayDetections;
    if (detections.isEmpty) {
      if (_isUncertain) {
        return _uncertainDescText(loc);
      }
      return loc.recommendationNoMosquito;
    }
    final vectors = detections.where((d) => d.isDengueVector).toList();
    if (vectors.isNotEmpty) {
      final names = vectors.map((d) => d.displayName).toSet().join(', ');
      return vectors.length == 1
          ? loc.recommendationDengueSingle(names)
          : loc.recommendationDengueMultiple(names);
    }
    final names = detections.map((d) => d.displayName).toSet().join(', ');
    final base = detections.length == 1
        ? loc.recommendationNonVectorSingle(names)
        : loc.recommendationNonVectorMultiple(names);
    final labelsLower = detections.map((d) => d.label.toLowerCase()).toSet();
    final buffer = StringBuffer(base);
    if (labelsLower.contains('anopheles')) {
      buffer.write('\n\n${loc.otherVectorNoteAnopheles}');
    }
    if (labelsLower.contains('culex')) {
      buffer.write('\n\n${loc.otherVectorNoteCulex}');
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final detections = _overlayDetections;
    final isPositive =
        !_isUncertain &&
        (widget.result.toLowerCase() == 'positive' || _hasAnyDengueVector);
    final savedScanCount = ref.watch(historyProvider).length;
    final resultColor = isPositive
        ? (detections.any((d) => d.riskLevel == 'high')
              ? _highRiskColor
              : _moderateRiskColor)
        : _isUncertain
        ? _uncertainColor
        : _neutralColor;
    final resultBgColor = isPositive
        ? (detections.any((d) => d.riskLevel == 'high')
              ? Colors.red.shade50
              : Colors.amber.shade50)
        : _isUncertain
        ? Colors.amber.shade50
        : Colors.blueGrey.shade50;
    final resultMessage = isPositive
        ? loc.dengueVectorLabel
        : _isUncertain
        ? loc.uncertainStatus
        : loc.notADengueVector;

    return SafeArea(
      child: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              // ── Image with bounding-box overlay ──────────────────────────
              if (widget.imagePath != null)
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _buildImageWithOverlay(resultColor),
                  ),
                ),

              // ── Overall risk banner ───────────────────────────────────────
              _buildOverallBanner(),

              // ── Per-detection cards + details ─────────────────────────────
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Section header
                    if (detections.isNotEmpty) ...[
                      Text(
                        detections.length == 1
                            ? loc.detectionResult
                            : loc.detectionResults(detections.length),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      // One card per detection
                      ...detections.asMap().entries.map(
                        (e) => _buildDetectionCard(e.value, e.key + 1),
                      ),
                      const SizedBox(height: 20),
                    ],

                    // ── Detection Details (all identified mosquitoes) ────────
                    if (detections.isNotEmpty ||
                        (!_isUncertain &&
                            (widget.savedDetectionCount ?? 0) > 0)) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                loc.detectionDetails,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 16),
                              _DetailRow(
                                label: loc.sampleType,
                                value: widget.sampleType,
                              ),
                              const Divider(),
                              _DetailRow(
                                label: detections.length == 1
                                    ? loc.mosquitoType
                                    : loc.primaryMosquito,
                                value: widget.mosquitoType,
                              ),
                              const Divider(),
                              _DetailRow(
                                label: loc.detectionDate,
                                value: MaterialLocalizations.of(
                                  context,
                                ).formatMediumDate(widget.testDate),
                              ),
                              const Divider(),
                              _DetailRow(
                                label: loc.result,
                                value: resultMessage,
                                valueColor: resultColor,
                              ),
                              const Divider(),
                              _DetailRow(
                                label: loc.confidence,
                                value:
                                    '${(widget.confidence * 100).toStringAsFixed(1)}%',
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],

                    // ── Recommendation Card ───────────────────────────────
                    Card(
                      color: resultBgColor,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  isPositive
                                      ? Icons.health_and_safety
                                      : Icons.info,
                                  color: resultColor,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  loc.recommendation,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: resultColor,
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _buildRecommendationText(loc),
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ── Persistent inline AI & medical disclaimer ─────────
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: Colors.grey.shade700,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              loc.resultInlineDisclaimer,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.4,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // ── Action Buttons ────────────────────────────────────
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                        },
                        icon: const Icon(Icons.home),
                        label: Text(loc.backToHomeBtn),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          backgroundColor: const Color(0xFF2ECC71),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!widget.isFromHistory) ...[
                      // ── Retry action for uncertain scans (source-aware) ──
                      if (_isUncertain && widget.canRetry) ...[
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () => Navigator.pop(context, true),
                            icon: Icon(
                              _isGallery
                                  ? Icons.photo_library_outlined
                                  : Icons.camera_alt_outlined,
                              size: 20,
                            ),
                            label: Text(
                              _isGallery
                                  ? loc.chooseAnotherPhoto
                                  : loc.retakePhoto,
                            ),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              backgroundColor: _uncertainColor,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      // ── Share Result (live camera dengue vectors only) ──
                      if (_hasAnyDengueVector &&
                          widget.allowSharing &&
                          !_isGallery) ...[
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: (_isQueued || _isSharing)
                                ? null
                                : _shareResult,
                            icon: _isSharing
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    _isQueued
                                        ? Icons.check_circle
                                        : Icons.share,
                                    size: 20,
                                  ),
                            label: Text(
                              _isQueued
                                  ? AppLocalizations.of(context)!.resultQueued
                                  : AppLocalizations.of(context)!.shareResult,
                            ),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              backgroundColor: _isQueued
                                  ? const Color(0xFF2ECC71)
                                  : const Color(0xFFE67E22),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ] else if (_hasAnyDengueVector &&
                          (!widget.allowSharing || _isGallery)) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.blueGrey.shade50,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.blueGrey.shade200,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.photo_library_outlined,
                                size: 18,
                                color: Colors.blueGrey.shade700,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  loc.galleryShareDisabledNote,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.blueGrey.shade800,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      // ── Record Result (local save only) ──

                      // Scan storage counter badge
                      if (!_isRecorded) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF3498DB,
                            ).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(
                                0xFF3498DB,
                              ).withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.folder_outlined,
                                size: 16,
                                color: Color(0xFF3498DB),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                loc.scanHistoryCounter(
                                  savedScanCount,
                                  _maxScans,
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF3498DB),
                                ),
                              ),
                              const Spacer(),
                              // Mini progress indicator
                              SizedBox(
                                width: 60,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: savedScanCount / _maxScans,
                                    backgroundColor: const Color(
                                      0xFF3498DB,
                                    ).withValues(alpha: 0.15),
                                    color: savedScanCount >= _maxScans
                                        ? const Color(0xFFF39C12)
                                        : const Color(0xFF3498DB),
                                    minHeight: 6,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // FIFO warning — only when at max capacity
                        if (savedScanCount >= _maxScans) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF3CD),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(
                                  0xFFF39C12,
                                ).withValues(alpha: 0.6),
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  color: Color(0xFFF39C12),
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    loc.maxScansWarning(_maxScans),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: Color(0xFF7D5A00),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],

                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: (_isRecorded || _isRecording)
                              ? null
                              : _recordResult,
                          icon: _isRecording
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  _isRecorded
                                      ? Icons.check_circle
                                      : Icons.save_outlined,
                                  size: 20,
                                ),
                          label: Text(
                            _isRecorded
                                ? AppLocalizations.of(context)!.resultRecorded
                                : AppLocalizations.of(context)!.recordResult,
                          ),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            backgroundColor: _isRecorded
                                ? const Color(0xFF2ECC71)
                                : _blue,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailRow({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: Colors.grey.shade600),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class DetectionOverlayPainter extends CustomPainter {
  final List<Detection> detections;
  final Size originalImageSize;
  final Color color;

  DetectionOverlayPainter({
    required this.detections,
    required this.originalImageSize,
    required this.color,
  });

  Rect _scaleBox(Rect box, Size size) {
    final scale = size.width / originalImageSize.width;
    return Rect.fromLTRB(
      box.left * scale,
      box.top * scale,
      box.right * scale,
      box.bottom * scale,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (int i = 0; i < detections.length; i++) {
      final detection = detections[i];
      // Match risk banner colors: aegypti = red, albopictus = amber, others = slate.
      final boxColor = detection.riskLevel == 'high'
          ? Colors.red
          : detection.riskLevel == 'moderate'
          ? const Color(0xFFF57F17)
          : const Color(0xFF455A64);

      final stroke = Paint()
        ..color = boxColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0;

      final scaledBox = _scaleBox(detection.boundingBox, size);
      if (scaledBox.width < 2 || scaledBox.height < 2) continue;

      canvas.drawRect(scaledBox, stroke);

      final label = detection.displayName;
      final textPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();

      final labelTop = math.max(0.0, scaledBox.top - textPainter.height - 4);
      final labelLeft = math.min(
        scaledBox.left,
        math.max(0.0, size.width - textPainter.width - 8),
      );
      final labelBgRect = Rect.fromLTWH(
        labelLeft,
        labelTop,
        textPainter.width + 8,
        textPainter.height + 4,
      );

      canvas.drawRect(
        labelBgRect,
        Paint()
          ..color = boxColor.withValues(alpha: 0.85)
          ..style = PaintingStyle.fill,
      );

      textPainter.paint(canvas, Offset(labelLeft + 4, labelTop + 2));
    }
  }

  @override
  bool shouldRepaint(covariant DetectionOverlayPainter oldDelegate) =>
      oldDelegate.detections != detections ||
      oldDelegate.originalImageSize != originalImageSize;
}
