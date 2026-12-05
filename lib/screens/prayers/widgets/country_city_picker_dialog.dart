import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/services/device_location_service.dart';
import '../../../core/services/prayer_times_service.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/services/system_notification_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/islamic_patterns.dart';
import '../../../core/utils/arabic_numbers.dart';
import '../../../core/utils/time_zone_rules.dart';
import '../../../data/locations_data.dart';
import '../../../models/location_model.dart';

class CountryCityPickerDialog extends StatefulWidget {
  final LocationModel currentLocation;
  final Function(LocationModel selectedLocation) onLocationSelected;

  const CountryCityPickerDialog({
    super.key,
    required this.currentLocation,
    required this.onLocationSelected,
  });

  @override
  State<CountryCityPickerDialog> createState() => _CountryCityPickerDialogState();
}

class _CountryCityPickerDialogState extends State<CountryCityPickerDialog> {
  late final TextEditingController _searchController;
  late String _selectedCountry;
  String _searchQuery = '';
  bool _isDetectingLocation = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _selectedCountry = LocationsData.availableCountries.contains(widget.currentLocation.country)
        ? widget.currentLocation.country
        : LocationsData.availableCountries.first;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _detectCurrentLocation() async {
    if (_isDetectingLocation) return;
    setState(() => _isDetectingLocation = true);

    // The phone's own position first (Android); the network estimate can be
    // a whole city off, or another country behind a VPN.
    LocationModel? detected;
    String? fallbackNote;
    if (DeviceLocationService.isSupported) {
      final device = await DeviceLocationService.detect();
      detected = device.location;
      if (detected == null) {
        fallbackNote = switch (device.failure) {
          DeviceLocationFailure.permissionDenied =>
            'لم يُسمح بالوصول إلى موقع الجهاز، فاستُخدم موقع تقريبي من الشبكة.',
          DeviceLocationFailure.disabled =>
            'خدمة الموقع مغلقة في الجهاز، فاستُخدم موقع تقريبي من الشبكة.',
          _ => 'تعذّر تحديد موقع الجهاز، فاستُخدم موقع تقريبي من الشبكة.',
        };
      }
    }
    detected ??= await PrayerTimesService.detectLocationFromNetwork();
    if (!mounted) return;
    setState(() => _isDetectingLocation = false);
    final messenger = ScaffoldMessenger.maybeOf(context);

    if (detected == null) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'تعذّر تحديد الموقع تلقائياً. اختر مدينتك من القائمة أو أدخل الإحداثيات يدوياً.',
            style: AppTypography.cairo(),
          ),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await _applyLocation(custom: detected);
    widget.onLocationSelected(detected);
    if (mounted) Navigator.pop(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          '${fallbackNote ?? 'تم تحديد موقعك.'}\n${detected.displayName} '
          '(${detected.latitude.toStringAsFixed(3)}، ${detected.longitude.toStringAsFixed(3)})',
          style: AppTypography.cairo(color: Colors.white),
        ),
        backgroundColor:
            fallbackNote == null ? AppColors.success : AppColors.warning,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _enterCoordinates() async {
    final custom = await showDialog<LocationModel>(
      context: context,
      builder: (_) => const ManualLocationDialog(),
    );
    if (custom == null || !mounted) return;
    await _applyLocation(custom: custom);
    widget.onLocationSelected(custom);
    if (mounted) Navigator.pop(context);
  }

  /// Saves the chosen location (a list city, or a [custom] one) and moves the
  /// OS adhan alarms to it right away, wherever the picker was opened from.
  Future<void> _applyLocation({LocationModel? custom, LocationModel? listed}) async {
    final storage = await StorageService.getInstance();
    if (custom != null) {
      await storage.saveCustomLocation(custom);
    } else if (listed != null) {
      await storage.saveCustomLocation(null);
      await storage.setPrayerLocation(
        listed.country,
        listed.city,
        listed.governorate,
      );
    }
    unawaited(SystemNotificationService.instance.scheduleUpcomingPrayerAlarms());
    unawaited(SystemNotificationService.instance.syncNextPrayerTrayStatus());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final countries = LocationsData.availableCountries;
    final normalizedQuery = ArabicUtils.normalizeArabic(_searchQuery);
    final isSearching = normalizedQuery.isNotEmpty;
    final baseList = isSearching
        ? LocationsData.allLocations
        : LocationsData.getLocationsForCountry(_selectedCountry);

    final locations = baseList.where((loc) {
      if (!isSearching) return true;
      final cityMatch = ArabicUtils.normalizeArabic(loc.city).contains(normalizedQuery);
      final govMatch = ArabicUtils.normalizeArabic(loc.governorate ?? '').contains(normalizedQuery);
      final countryMatch = ArabicUtils.normalizeArabic(loc.country).contains(normalizedQuery);
      return cityMatch || govMatch || countryMatch;
    }).toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      child: Container(
        padding: const EdgeInsets.all(18),
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Bar: Title, Islamic Star & Close Button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CustomPaint(
                          painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'تحديد المحافظة والمدينة',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.cairo(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 10),

            OutlinedButton.icon(
              onPressed: _isDetectingLocation ? null : _detectCurrentLocation,
              icon: _isDetectingLocation
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 18),
              label: Text(
                _isDetectingLocation
                    ? 'جاري تحديد موقعك التلقائي...'
                    : DeviceLocationService.isSupported
                        ? 'تحديد موقعي تلقائياً (GPS)'
                        : 'تحديد موقعي تلقائياً عبر الشبكة',
                style: AppTypography.cairo(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
            ),
            // Hidden while typing a search (the keyboard leaves little room);
            // a search with no match offers the same button.
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _isDetectingLocation ? null : _enterCoordinates,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
                  label: Text(
                    'مدينتي غير موجودة؟ أدخل الإحداثيات يدوياً',
                    style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              )
            else
              const SizedBox(height: 10),

            // Search Bar
            TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _searchQuery = val.trim()),
              decoration: InputDecoration(
                hintText: 'ابحث باسم المحافظة أو المدينة (مثال: الدقهلية، المنصورة، طنطا)...',
                hintStyle: AppTypography.cairo(fontSize: 12.5, color: AppColors.textMuted),
                prefixIcon: const Icon(Icons.search_rounded, color: AppColors.gold, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: isDark ? AppColors.darkCard : AppColors.parchment,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: AppColors.gold.withValues(alpha: 0.2)),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Country Horizontal Selector Chips
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: countries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final country = countries[index];
                  final isSelected = country == _selectedCountry;
                  return ChoiceChip(
                    label: Text(
                      country,
                      style: AppTypography.cairo(
                        fontSize: 12,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? Colors.white : (isDark ? Colors.white70 : AppColors.textDark),
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: AppColors.primary,
                    onSelected: (_) {
                      _searchController.clear();
                      setState(() {
                        _selectedCountry = country;
                        _searchQuery = '';
                      });
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 8),

            // Info Banner for Egyptian Governorates
            if (_selectedCountry == 'مصر')
              Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: isDark ? 0.12 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: AppColors.gold, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'تشمل جميع محافظات مصر الـ 27 بالتوقيت الدقيق لهيئة المساحة المصرية',
                        style: AppTypography.cairo(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark ? AppColors.goldLight : AppColors.goldDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),

            // Governorates & Cities List
            Expanded(
              child: locations.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'لا توجد محافظة أو مدينة مطابقة لبحثك',
                              textAlign: TextAlign.center,
                              style: AppTypography.cairo(color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: _enterCoordinates,
                              icon: const Icon(Icons.edit_location_alt_rounded, size: 18),
                              label: Text('إدخال إحداثيات مدينتي',
                                  style: AppTypography.cairo(fontSize: 12.5)),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: locations.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, index) {
                        final loc = locations[index];
                        final isCurrent = loc.country == widget.currentLocation.country &&
                            loc.city == widget.currentLocation.city;

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          leading: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? AppColors.success.withValues(alpha: 0.15)
                                  : AppColors.gold.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              isCurrent ? Icons.check_circle_rounded : Icons.location_on_rounded,
                              color: isCurrent ? AppColors.success : AppColors.gold,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            isSearching ? loc.displayName : loc.shortDisplayName,
                            style: AppTypography.cairo(
                              fontSize: 14.5,
                              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w600,
                              color: isCurrent ? AppColors.primaryAccent : (isDark ? Colors.white : AppColors.textDark),
                            ),
                          ),
                          subtitle: Text(
                            '${loc.methodName} • خط عرض ${loc.latitude.toStringAsFixed(2)}°',
                            style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                          ),
                          trailing: isCurrent
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppColors.success.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    'المحددة حالياً',
                                    style: AppTypography.cairo(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.success,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.textMuted),
                          onTap: () async {
                            await _applyLocation(listed: loc);
                            widget.onLocationSelected(loc);
                            if (context.mounted) Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reads a coordinate typed with Arabic or Latin digits ("٣٠٫٠٤", "30,04",
/// "30.04°"). Returns null if it is not a number.
@visibleForTesting
double? parseCoordinateInput(String raw) {
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  const persianDigits = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in raw.trim().split('')) {
    final a = arabicDigits.indexOf(ch);
    final p = persianDigits.indexOf(ch);
    if (a >= 0) {
      b.write(a);
    } else if (p >= 0) {
      b.write(p);
    } else if (ch == '٫' || ch == ',') {
      b.write('.');
    } else if (ch == '−' || ch == '–') {
      b.write('-');
    } else if (ch != '°' && ch != ' ') {
      b.write(ch);
    }
  }
  return double.tryParse(b.toString());
}

/// Splits "30.0444, 31.2357" (as copied from a map app) into latitude and
/// longitude. Returns null unless both halves are valid numbers.
@visibleForTesting
({double lat, double lon})? parseCoordinatePair(String raw) {
  final parts = raw.trim().split(RegExp(r'\s*[,،;]\s+|\s*[،;]\s*|\s+'));
  if (parts.length != 2) return null;
  final lat = parseCoordinateInput(parts[0]);
  final lon = parseCoordinateInput(parts[1]);
  if (lat == null || lon == null) return null;
  return (lat: lat, lon: lon);
}

/// Builds a location from coordinates the user types, for places that are
/// not in the city list.
class ManualLocationDialog extends StatefulWidget {
  const ManualLocationDialog({super.key});

  @override
  State<ManualLocationDialog> createState() => _ManualLocationDialogState();
}

class _ManualLocationDialogState extends State<ManualLocationDialog> {
  final _formKey = GlobalKey<FormState>();
  final _cityController = TextEditingController();
  final _countryController = TextEditingController();
  final _latController = TextEditingController();
  final _lonController = TextEditingController();
  late double _offset;
  DstSchedule? _dst;

  static const Map<DstSchedule?, String> _dstLabels = {
    null: 'تلقائي حسب الدولة',
    DstSchedule.none: 'لا يوجد توقيت صيفي',
    DstSchedule.europe: 'أوروبا (مارس – أكتوبر)',
    DstSchedule.northAmerica: 'أمريكا الشمالية (مارس – نوفمبر)',
    DstSchedule.egypt: 'مصر',
    DstSchedule.palestine: 'فلسطين',
    DstSchedule.lebanon: 'لبنان',
    DstSchedule.jerusalem: 'القدس',
    DstSchedule.morocco: 'المغرب (ساعة أقل في رمضان)',
    DstSchedule.australiaSouthEast: 'جنوب شرق أستراليا',
    DstSchedule.newZealand: 'نيوزيلندا',
    DstSchedule.chile: 'تشيلي',
  };

  static List<double> _offsetChoices(double current) {
    final set = <double>{
      for (int i = -24; i <= 28; i++) i / 2,
      5.75,
      8.75,
      12.75,
      current,
    };
    return set.toList()..sort();
  }

  static String _offsetLabel(double h) {
    final sign = h < 0 ? '−' : '+';
    final totalMinutes = (h.abs() * 60).round();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    final text = minutes == 0
        ? '$sign$hours'
        : '$sign$hours:${minutes.toString().padLeft(2, '0')}';
    return 'UTC$text';
  }

  @override
  void initState() {
    super.initState();
    // The offset in effect now on this device is the right answer for most
    // people entering their own city.
    _offset = DateTime.now().timeZoneOffset.inMinutes / 60.0;
  }

  @override
  void dispose() {
    _cityController.dispose();
    _countryController.dispose();
    _latController.dispose();
    _lonController.dispose();
    super.dispose();
  }

  void _onLatitudeChanged(String value) {
    final pair = parseCoordinatePair(value);
    if (pair == null) return;
    _latController.text = pair.lat.toString();
    _lonController.text = pair.lon.toString();
  }

  String? _validateCoordinate(String? value, double limit) {
    final v = parseCoordinateInput(value ?? '');
    if (v == null) return 'أدخل رقماً، مثل ٣٠.٠٤٤';
    if (v.abs() > limit) {
      return 'يجب أن يكون بين −${limit.toInt()} و ${limit.toInt()}';
    }
    return null;
  }

  void _save() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lat = parseCoordinateInput(_latController.text)!;
    final lon = parseCoordinateInput(_lonController.text)!;
    final city = _cityController.text.trim();
    final country = _countryController.text.trim();
    final location = PrayerTimesService.buildLocationFromCoordinates(
      country: country.isEmpty ? 'موقع مخصص' : country,
      city: city.isEmpty ? 'موقعي' : city,
      countryCode: '',
      latitude: lat,
      longitude: lon,
      utcOffset: _offset,
      timeZoneId: _dst == null ? null : TimeZoneRules.representativeZone[_dst],
    );
    Navigator.pop(context, location);
  }

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: AppTypography.cairo(fontSize: 12.5),
        hintStyle: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  @override
  Widget build(BuildContext context) {
    final offsets = _offsetChoices(_offset);
    const numberKeyboard =
        TextInputType.numberWithOptions(decimal: true, signed: true);
    return AlertDialog(
      title: Text('إدخال الإحداثيات يدوياً',
          style: AppTypography.cairo(fontWeight: FontWeight.bold, fontSize: 16)),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SizedBox(
          width: double.maxFinite,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'انسخ الإحداثيات من تطبيق الخرائط (اضغط مطولاً على مكانك) '
                    'والصقها في خانة خط العرض.',
                    style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _cityController,
                    decoration: _decoration('اسم المدينة', hint: 'مثال: برلين'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _countryController,
                    decoration: _decoration('الدولة (لاختيار طريقة الحساب)',
                        hint: 'مثال: ألمانيا أو Germany'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const ValueKey('manual_latitude'),
                    controller: _latController,
                    keyboardType: numberKeyboard,
                    textDirection: TextDirection.ltr,
                    onChanged: _onLatitudeChanged,
                    validator: (v) => _validateCoordinate(v, 90),
                    decoration: _decoration('خط العرض (Latitude)', hint: '52.5200'),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    key: const ValueKey('manual_longitude'),
                    controller: _lonController,
                    keyboardType: numberKeyboard,
                    textDirection: TextDirection.ltr,
                    validator: (v) => _validateCoordinate(v, 180),
                    decoration: _decoration('خط الطول (Longitude)', hint: '13.4050'),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<double>(
                    isExpanded: true,
                    initialValue: _offset,
                    decoration: _decoration('فرق التوقيت الحالي عن غرينتش'),
                    items: [
                      for (final o in offsets)
                        DropdownMenuItem(
                          value: o,
                          child: Text(_offsetLabel(o),
                              textDirection: TextDirection.ltr,
                              style: AppTypography.cairo(fontSize: 13)),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _offset = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<DstSchedule?>(
                    isExpanded: true,
                    initialValue: _dst,
                    decoration: _decoration('التوقيت الصيفي'),
                    items: [
                      for (final e in _dstLabels.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.cairo(fontSize: 13)),
                        ),
                    ],
                    onChanged: (v) => setState(() => _dst = v),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'يمكنك تغيير طريقة الحساب لاحقاً من الإعدادات.',
                    style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('إلغاء', style: AppTypography.cairo()),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: _save,
          child: Text('حفظ الموقع', style: AppTypography.cairo(color: Colors.white)),
        ),
      ],
    );
  }
}
