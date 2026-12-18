import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;

/// Service that monitors network connectivity and provides a broadcast stream of online status.
class ConnectivityService {
  static final ConnectivityService _instance = ConnectivityService._internal();
  factory ConnectivityService() => _instance;
  ConnectivityService._internal();

  static final Uri _probeUri = Uri.parse(
    'https://clients3.google.com/generate_204',
  );

  final _connectivityStreamController = StreamController<bool>.broadcast();

  /// Broadcast stream emitting the current online status (`true` for connected, `false` otherwise).
  Stream<bool> get connectivityStream => _connectivityStreamController.stream;

  /// Initializes connectivity listening and emits online status changes.
  /// Should be called once during app startup.
  void init() {
    Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) async {
      final hasInternet = await hasInternetAccess();
      _connectivityStreamController.add(hasInternet);
    });
  }

  /// Checks if the device has an active internet connection.
  ///
  /// First checks network interfaces via `Connectivity().checkConnectivity()`.
  /// If an interface is present, performs a lightweight HTTP probe against
  /// Google's dedicated `generate_204` endpoint (decoupled from OpenStreetMap
  /// tile servers so tile throttling cannot affect app reachability checks).
  Future<bool> hasInternetAccess() async {
    final List<ConnectivityResult> connectivityResults = await Connectivity()
        .checkConnectivity();
    if (connectivityResults.isEmpty ||
        connectivityResults.every((r) => r == ConnectivityResult.none)) {
      return false;
    }

    try {
      final response = await http
          .head(_probeUri)
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 204 ||
          (response.statusCode >= 200 && response.statusCode < 400);
    } catch (_) {
      return false;
    }
  }
}
