import 'package:flutter/services.dart';
import 'platform_notifier.dart';

class CompassReading {
  /// Direction the top of the phone points to, degrees clockwise from true north.
  final double heading;

  /// Magnetometer calibration: 0 unreliable … 3 high, −1 unknown.
  final int accuracy;

  const CompassReading({required this.heading, required this.accuracy});

  bool get needsCalibration => accuracy >= 0 && accuracy <= 1;
}

/// Live device heading from the phone's compass sensor (Android only).
class CompassService {
  static const EventChannel _channel =
      EventChannel('com.sakeenah.sakeenah/compass');

  static bool get isSupported => PlatformNotifier.isAndroid;

  /// Emits readings while listened to. [latitude]/[longitude] are used to turn
  /// magnetic north into true north. Errors with `NO_SENSOR` when the device
  /// has no compass.
  static Stream<CompassReading> headingStream({
    required double latitude,
    required double longitude,
  }) {
    return _channel
        .receiveBroadcastStream({'latitude': latitude, 'longitude': longitude})
        .map((event) {
      final map = event as Map<dynamic, dynamic>;
      return CompassReading(
        heading: (map['heading'] as num).toDouble(),
        accuracy: (map['accuracy'] as num?)?.toInt() ?? -1,
      );
    });
  }
}
