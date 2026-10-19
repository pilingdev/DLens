import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter/foundation.dart';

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

  /// Checks if location permission is granted and location services are enabled.
  Future<bool> checkAndRequestPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        return false;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return false;
    }

    return true;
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

  /// Requests permission if needed, and fetches the current device position.
  /// Uses a multi-tiered approach:
  /// 1. Tries Google Play Services Fused Location (Wi-Fi + GPS + Cell, accurate indoors).
  /// 2. Falls back to Android LocationManager if Play Services fails.
  /// 3. Falls back to last known cached position if fresh fix times out.
  Future<Position?> getCurrentPosition() async {
    final hasPermission = await checkAndRequestPermission();
    if (!hasPermission) {
      return null;
    }

    // Attempt 1: Standard high accuracy (Google Play Services Fused Location Provider on Android)
    // Fused Location uses Wi-Fi BSSID triangulation and sensors, giving accurate indoor positioning.
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return pos;
    } catch (e) {
      debugPrint('Fused location failed/timed out, attempting fallback: $e');
    }

    // Attempt 2: Fallback to Android native LocationManager (if Play Services is unavailable)
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: AndroidSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: const Duration(seconds: 8),
            forceLocationManager: true,
          ),
        );
        return pos;
      } catch (e) {
        debugPrint('LocationManager fallback failed/timed out: $e');
      }
    }

    // Attempt 3: Return last known cached position so user isn't dumped at Manila default
    final cached = await getLastKnownPosition();
    if (cached != null) {
      debugPrint('Using last known cached position as fallback');
      return cached;
    }

    return null;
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
