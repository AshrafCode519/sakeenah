import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../models/location_model.dart';
import 'prayer_times_service.dart';

enum DeviceLocationFailure { permissionDenied, disabled, timeout, unavailable }

class DeviceLocationResult {
  final LocationModel? location;
  final DeviceLocationFailure? failure;

  const DeviceLocationResult.success(LocationModel this.location) : failure = null;
  const DeviceLocationResult.failed(DeviceLocationFailure this.failure)
      : location = null;
}

/// The phone's own position (Android), for users whose city is not in the
/// list or whose network location is wrong. City-level accuracy is enough
/// for prayer times, so only coarse location is requested.
class DeviceLocationService {
  DeviceLocationService._();

  static const MethodChannel _channel =
      MethodChannel('com.sakeenah.sakeenah/location');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<DeviceLocationResult> detect() async {
    if (!isSupported) {
      return const DeviceLocationResult.failed(DeviceLocationFailure.unavailable);
    }
    try {
      // Includes the time the user spends on the permission prompt.
      final raw = await _channel
          .invokeMapMethod<String, dynamic>('getCurrentLocation')
          .timeout(const Duration(minutes: 2));
      final loc = raw == null ? null : locationFromFix(raw);
      if (loc == null) {
        return const DeviceLocationResult.failed(
            DeviceLocationFailure.unavailable);
      }
      return DeviceLocationResult.success(loc);
    } on PlatformException catch (e) {
      return DeviceLocationResult.failed(switch (e.code) {
        'PERMISSION_DENIED' => DeviceLocationFailure.permissionDenied,
        'LOCATION_DISABLED' => DeviceLocationFailure.disabled,
        'TIMEOUT' => DeviceLocationFailure.timeout,
        _ => DeviceLocationFailure.unavailable,
      });
    } catch (_) {
      return const DeviceLocationResult.failed(
          DeviceLocationFailure.unavailable);
    }
  }

  /// Turns the native fix (coordinates, reverse-geocoded names and the
  /// device's time zone) into a location.
  @visibleForTesting
  static LocationModel? locationFromFix(Map<String, dynamic> raw, {DateTime? now}) {
    final lat = (raw['latitude'] as num?)?.toDouble();
    final lon = (raw['longitude'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    final offsetMinutes = (raw['utcOffsetMinutes'] as num?)?.toInt() ??
        (now ?? DateTime.now()).timeZoneOffset.inMinutes;
    String text(String key) {
      final v = raw[key];
      return v is String ? v.trim() : '';
    }

    final tz = text('timeZoneId');
    return PrayerTimesService.buildLocationFromCoordinates(
      country: text('country'),
      city: text('city'),
      countryCode: text('countryCode').toUpperCase(),
      latitude: lat,
      longitude: lon,
      utcOffset: offsetMinutes / 60.0,
      timeZoneId: tz.isEmpty ? null : tz,
      now: now,
    );
  }
}
