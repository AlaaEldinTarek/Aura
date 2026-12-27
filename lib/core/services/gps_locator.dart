import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Gets the phone's position without repeating Google's "Location Accuracy"
/// prompt (F77, docs/designs/fix-f77-location-prompt-loop.md).
///
/// Google's location call may open that prompt. Once the user refuses it, this
/// app run uses Android's built-in location service, which never shows it.
class GpsLocator {
  GpsLocator({
    required this.googlePosition,
    required this.systemPosition,
    required this.lastKnownPosition,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// The call that may open Google's prompt.
  final Future<Position> Function() googlePosition;

  /// A new position from the built-in service. It must have a time limit.
  final Future<Position> Function() systemPosition;

  /// The last position the phone knows, or null.
  final Future<Position?> Function() lastKnownPosition;

  final DateTime Function() _now;

  /// Same limit as the location cache in `PrayerTimesNotifier`.
  static const Duration _freshAge = Duration(minutes: 15);

  bool _googleRefused = false;
  Future<Position>? _inFlight;

  /// Calls made while one is running share its result: closing the prompt
  /// resumes the app, and that resume asks for the location again.
  Future<Position> locate() =>
      _inFlight ??= _locate().whenComplete(() => _inFlight = null);

  Future<Position> _locate() async {
    if (!_googleRefused) {
      try {
        return await googlePosition();
      } on LocationServiceDisabledException {
        _googleRefused = true;
        debugPrint('LocationService: Google location refused, '
            'using the built-in service');
      }
    }

    final last = await _lastKnownOrNull();
    if (last != null && _now().difference(last.timestamp) <= _freshAge) {
      return last;
    }
    try {
      return await systemPosition();
    } catch (e) {
      if (last == null) rethrow;
      debugPrint('LocationService: No new position ($e), using the last one');
      return last;
    }
  }

  Future<Position?> _lastKnownOrNull() async {
    try {
      return await lastKnownPosition();
    } catch (e) {
      debugPrint('LocationService: No last known position: $e');
      return null;
    }
  }
}
