class LocationModel {
  final String country;
  final String city;
  final String? governorate;
  final double latitude;
  final double longitude;

  /// Base (standard/winter) UTC offset in hours. Daylight saving is applied on
  /// top of it by `TimeZoneRules` (Morocco: +1, minus an hour during Ramadan).
  final double utcOffset;
  final String methodName;
  final int methodId;
  final double fajrAngle;
  final double ishaAngle;
  final bool ishaInterval90;

  /// IANA time-zone id (e.g. `Europe/London`) when known, such as for
  /// locations detected over the network. Used to pick the DST rules.
  final String? timeZoneId;

  const LocationModel({
    required this.country,
    required this.city,
    this.governorate,
    required this.latitude,
    required this.longitude,
    required this.utcOffset,
    required this.methodName,
    this.methodId = 5,
    this.fajrAngle = 18.0,
    this.ishaAngle = 17.5,
    this.ishaInterval90 = false,
    this.timeZoneId,
  });

  String get governorateName => governorate ?? city;

  /// Full display name e.g. "محافظة الدقهلية (المنصورة) - مصر" or "محافظة القاهرة - مصر"
  String get displayName {
    if (governorate != null && governorate != city) {
      return '$governorate ($city)، $country';
    }
    return '${governorate ?? city}، $country';
  }

  /// Short display name for headers and pills e.g. "محافظة الدقهلية (المنصورة)" or "محافظة القاهرة"
  String get shortDisplayName {
    if (governorate != null && governorate != city) {
      return '$governorate ($city)';
    }
    return governorate ?? city;
  }

  LocationModel copyWith({
    double? utcOffset,
    String? methodName,
    int? methodId,
    double? fajrAngle,
    double? ishaAngle,
    bool? ishaInterval90,
  }) {
    return LocationModel(
      country: country,
      city: city,
      governorate: governorate,
      latitude: latitude,
      longitude: longitude,
      utcOffset: utcOffset ?? this.utcOffset,
      methodName: methodName ?? this.methodName,
      methodId: methodId ?? this.methodId,
      fajrAngle: fajrAngle ?? this.fajrAngle,
      ishaAngle: ishaAngle ?? this.ishaAngle,
      ishaInterval90: ishaInterval90 ?? this.ishaInterval90,
      timeZoneId: timeZoneId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'country': country,
      'city': city,
      'governorate': governorate,
      'latitude': latitude,
      'longitude': longitude,
      'utcOffset': utcOffset,
      'methodName': methodName,
      'methodId': methodId,
      'fajrAngle': fajrAngle,
      'ishaAngle': ishaAngle,
      'ishaInterval90': ishaInterval90,
      'timeZoneId': timeZoneId,
      // Marks utcOffset as the base offset (saves before v3.2 stored the
      // offset current at detection time, which may have included DST).
      'offsetIsStandard': true,
    };
  }
}
