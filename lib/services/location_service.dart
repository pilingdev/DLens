import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Granular outcome for [LocationService.getCurrentPositionWithStatus] so UI
/// callers can guide users to enable GPS vs. grant app permission in settings.
enum LocationStatus {
  ok,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  unavailable,
}

class LocationResult {
  final LocationStatus status;
  final Position? position;

  const LocationResult(this.status, [this.position]);
}

class LocationService {
  static final LocationService _instance = LocationService._internal();
  factory LocationService() => _instance;
  LocationService._internal();

  /// Gets the last known position stored by the OS (instantaneous).
  Future<Position?> getLastKnownPosition() async {
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  /// Checks if location services are enabled and requests permission if needed.
  Future<LocationStatus> checkPermissionStatus() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return LocationStatus.serviceDisabled;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return LocationStatus.permissionDenied;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return LocationStatus.permissionDeniedForever;
    }

    return LocationStatus.ok;
  }

  /// Checks if location permission is granted and location services are enabled.
  Future<bool> checkAndRequestPermission() async {
    return (await checkPermissionStatus()) == LocationStatus.ok;
  }

  /// Checks whether precise location accuracy is granted (vs approximate/coarse).
  Future<bool> isPreciseAccuracy() async {
    try {
      final status = await Geolocator.getLocationAccuracy();
      return status == LocationAccuracyStatus.precise;
    } catch (_) {
      return true;
    }
  }

  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  /// Fetches the current device position along with a specific [LocationStatus]
  /// when unavailable.
  ///
  /// Uses a multi-tiered approach:
  /// 1. Google Play Services Fused Location (Wi-Fi + GPS + Cell, accurate indoors).
  /// 2. Android native LocationManager fallback if Play Services fails.
  /// 3. Last known cached position if fresh fix times out.
  Future<LocationResult> getCurrentPositionWithStatus() async {
    final status = await checkPermissionStatus();
    if (status != LocationStatus.ok) {
      return LocationResult(status);
    }

    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LocationResult(LocationStatus.ok, pos);
    } catch (e) {
      debugPrint('Fused location failed/timed out, attempting fallback: $e');
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: const Duration(seconds: 8),
            forceLocationManager: true,
          ),
        );
        return LocationResult(LocationStatus.ok, pos);
      } catch (e) {
        debugPrint('LocationManager fallback failed/timed out: $e');
      }
    }

    final cached = await getLastKnownPosition();
    if (cached != null) {
      debugPrint('Using last known cached position as fallback');
      return LocationResult(LocationStatus.ok, cached);
    }

    return const LocationResult(LocationStatus.unavailable);
  }

  /// Convenience wrapper returning only the [Position], or `null` on failure.
  Future<Position?> getCurrentPosition() async {
    return (await getCurrentPositionWithStatus()).position;
  }

  /// Real-time position stream to refine location as GPS satellites and Wi-Fi locks settle in.
  Stream<Position> getPositionStream({int distanceFilterMeters = 3}) {
    final LocationSettings locationSettings;
    if (defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: distanceFilterMeters,
        intervalDuration: const Duration(seconds: 3),
      );
    } else {
      locationSettings = LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: distanceFilterMeters,
      );
    }
    return Geolocator.getPositionStream(locationSettings: locationSettings);
  }

  /// Converts a Position object into a "lat,lng" string suitable for storage.
  String toLocationString(Position p) {
    return '${p.latitude},${p.longitude}';
  }

  /// Parses a "lat,lng" string back into a LatLng object.
  LatLng? parseLocationString(String? locationString) {
    if (locationString == null || !locationString.contains(',')) return null;
    try {
      final parts = locationString.split(',');
      return LatLng(double.parse(parts[0]), double.parse(parts[1]));
    } catch (e) {
      return null;
    }
  }
}
