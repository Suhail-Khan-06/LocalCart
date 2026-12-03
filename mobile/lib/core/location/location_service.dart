import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

enum LocationProblem {
  serviceOff('Location is turned off. Turn it on in quick settings and try again.'),
  denied('Location permission was denied. You can still drag the map to your address.'),
  deniedForever('Location permission is blocked for LocalCart. Enable it in app settings.'),
  timeout('Couldn\'t get a GPS fix. Move near a window or drag the map instead.');

  const LocationProblem(this.message);
  final String message;
}

class LocationException implements Exception {
  const LocationException(this.problem);
  final LocationProblem problem;

  @override
  String toString() => problem.message;
}

/// Device GPS via geolocator (free, on-device; no Maps API key). Asks for permission
/// only when the user taps "Use my current location".
class LocationService {
  static const _timeLimit = Duration(seconds: 15);

  // On Android, read GPS through the platform LocationManager rather than the Play Services
  // fused provider: it needs no Google "Location Accuracy" opt-in and works without Play Services.
  LocationSettings get _settings => defaultTargetPlatform == TargetPlatform.android
      ? AndroidSettings(accuracy: LocationAccuracy.high, timeLimit: _timeLimit, forceLocationManager: true)
      : const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: _timeLimit);

  Future<LatLng> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw const LocationException(LocationProblem.serviceOff);
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.deniedForever) throw const LocationException(LocationProblem.deniedForever);
    if (permission == LocationPermission.denied) throw const LocationException(LocationProblem.denied);
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: _settings);
      return LatLng(p.latitude, p.longitude);
    } on Exception {
      // A recent cached fix is better than nothing indoors.
      final last = await Geolocator.getLastKnownPosition(forceAndroidLocationManager: true);
      if (last != null) return LatLng(last.latitude, last.longitude);
      throw const LocationException(LocationProblem.timeout);
    }
  }

  Future<bool> openSettings() => Geolocator.openAppSettings();
}

final locationServiceProvider = Provider<LocationService>((ref) => LocationService());

/// Straight-line distance in km (the backend uses the same haversine formula for delivery radius).
double distanceKm(LatLng a, LatLng b) => const Distance().as(LengthUnit.Meter, a, b) / 1000;

/// Default map centre when nothing better is known: central Bengaluru.
const bengaluru = LatLng(12.9716, 77.5946);
