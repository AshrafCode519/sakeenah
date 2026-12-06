import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/services/prayer_times_service.dart';
import '../../core/services/ramadan_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/locations_data.dart';
import '../../models/location_model.dart';
import '../ramadan/imsakiya_screen.dart';
import '../ramadan/ramadan_card.dart';
import '../widgets/alert_health_banner.dart';
import '../widgets/tab_reactivation.dart';
import 'widgets/country_city_picker_dialog.dart';
import 'widgets/qibla_compass_card.dart';

class PrayersScreen extends StatefulWidget {
  const PrayersScreen({super.key});

  @override
  State<PrayersScreen> createState() => _PrayersScreenState();
}

class _PrayersScreenState extends State<PrayersScreen>
    with TabReactivation<PrayersScreen> {
  LocationModel _currentLocation = LocationsData.allLocations.first;
  List<PrayerTimeItem> _prayers = [];
  int _methodOverride = 0;
  bool _hanafiAsr = false;
  int _hijriOffsetDays = 0;
  bool _ramadanMode = true;
  bool _isLoading = true;

  /// A reload with times already on screen: they stay visible (and the
  /// scroll position kept) under a thin progress bar.
  bool _isRefreshing = false;
  bool _isOfflineEstimate = false;
  bool _isDetecting = false;
  String _loadedDateKey = '';
  List<PrayerTimeItem> _yesterdayPrayers = const [];
  List<PrayerTimeItem> _tomorrowPrayers = const [];
  Timer? _timer;
  bool _fetchingTomorrow = false;

  @override
  void initState() {
    super.initState();
    _loadLocationAndPrayers();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !isTabShown) return;
      final now = PrayerTimesService.nowInLocation(_currentLocation);
      final todayKey = '${now.year}-${now.month}-${now.day}';
      if (_loadedDateKey.isNotEmpty && todayKey != _loadedDateKey) {
        _loadLocationAndPrayers();
      } else if (_prayers.isNotEmpty) {
        setState(() {
          _prayers = PrayerTimesService.markNextPrayer(_prayers, referenceTime: now);
        });
        _ensureTomorrowAfterIsha(now);
      }
    });
  }

  @override
  void onTabShownAgain() {
    // Back on this tab: pick up location or method changes made elsewhere.
    if (_loadedDateKey.isNotEmpty) _loadLocationAndPrayers();
  }

  /// After Isha the countdown runs to tomorrow's Fajr; its exact time is
  /// fetched once (usually already cached by the alarm scheduler).
  Future<void> _ensureTomorrowAfterIsha(DateTime now) async {
    if (_fetchingTomorrow || _tomorrowPrayers.isNotEmpty) return;
    if (_prayers.any((p) => p.time.isAfter(now))) return;
    _fetchingTomorrow = true;
    try {
      final tomorrow = await PrayerTimesService.tomorrowPrayerTimes(
        _currentLocation,
        hanafiAsrOverride: _hanafiAsr,
      );
      if (mounted) setState(() => _tomorrowPrayers = tomorrow);
    } catch (_) {
    } finally {
      _fetchingTomorrow = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadLocationAndPrayers() async {
    final storage = await StorageService.getInstance();
    final baseLoc = storage.getCustomLocation() ??
        LocationsData.getLocation(
          storage.selectedCountry,
          storage.selectedCity,
          storage.selectedGovernorate,
        );
    final methodOverride = storage.prayerCalculationMethodOverride;
    final hanafi = storage.useHanafiAsr;
    final hijriOffset = storage.hijriOffsetDays;
    final ramadanMode = storage.ramadanModeEnabled;
    final loc = PrayerTimesService.applyMethodOverride(baseLoc, methodOverride);
    final now = PrayerTimesService.nowInLocation(loc);

    if (mounted) {
      setState(() {
        _currentLocation = loc;
        _methodOverride = methodOverride;
        _hanafiAsr = hanafi;
        _hijriOffsetDays = hijriOffset;
        _ramadanMode = ramadanMode;
        if (_prayers.isEmpty) {
          _isLoading = true;
        } else {
          _isRefreshing = true;
        }
      });
    }

    final times = await PrayerTimesService.fetchPrayerTimesWithFallback(
      loc,
      hanafiAsrOverride: hanafi,
    );
    // Before Fajr the current night began at yesterday's Maghrib.
    final yesterday = await PrayerTimesService.prayerTimesForDateOffline(
      loc,
      DateTime(now.year, now.month, now.day - 1),
      hanafiAsrOverride: hanafi,
    );
    SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
    if (mounted) {
      setState(() {
        _prayers = times;
        _yesterdayPrayers = yesterday;
        // Tomorrow is fetched again when needed (settings may have changed).
        _tomorrowPrayers = const [];
        _isOfflineEstimate =
            PrayerTimesService.isTodayOfflineEstimate(loc, hanafiAsr: hanafi);
        _loadedDateKey = '${now.year}-${now.month}-${now.day}';
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Future<void> _autoDetectLocation() async {
    if (_isDetecting) return;
    setState(() => _isDetecting = true);
    final detected = await PrayerTimesService.detectLocationFromNetwork();
    if (!mounted) return;
    setState(() => _isDetecting = false);

    if (detected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تعذّر تحديد الموقع عبر الشبكة، يمكنك اختيار المدينة يدوياً',
            style: AppTypography.cairo(),
          ),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final storage = await StorageService.getInstance();
    await storage.saveCustomLocation(detected);
    await _loadLocationAndPrayers();
  }

  IconData _getPrayerIcon(String nameEnglish) {
    switch (nameEnglish) {
      case 'Fajr':
        return Icons.wb_twilight_rounded;
      case 'Sunrise':
        return Icons.wb_sunny_outlined;
      case 'Dhuhr':
        return Icons.wb_sunny_rounded;
      case 'Asr':
        return Icons.light_mode_rounded;
      case 'Maghrib':
        return Icons.nights_stay_outlined;
      case 'Isha':
      default:
        return Icons.bedtime_rounded;
    }
  }

  String _formatCountdown(Duration d) {
    final totalSeconds = d.inSeconds.clamp(0, 86400);
    final h = (totalSeconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return ArabicUtils.toArabicDigits('$h:$m:$s');
  }

  String _formatTimeArabic(DateTime dt) => PrayerTimesService.formatTimeArabic(dt);

  void _openLocationPicker() {
    showDialog(
      context: context,
      builder: (ctx) => CountryCityPickerDialog(
        currentLocation: _currentLocation,
        onLocationSelected: (_) {
          _loadLocationAndPrayers();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = PrayerTimesService.nowInLocation(_currentLocation);
    final nightThirds = PrayerTimesService.currentNightThirds(
      cityNow: now,
      today: _prayers,
      yesterday: _yesterdayPrayers,
    );
    final nextPrayer = PrayerTimesService.upcomingPrayer(
      _prayers,
      now,
      tomorrow: _tomorrowPrayers,
    );
    final nextIsTomorrow =
        nextPrayer != null && PrayerTimesService.isOnLaterDay(nextPrayer, now);
    final hijri = PrayerTimesService.hijriDateLabel(
      now,
      offsetDays: _hijriOffsetDays,
      todayPrayers: _prayers,
    );
    final remaining = nextPrayer != null
        ? PrayerTimesService.timeUntilNextPrayer(nextPrayer, now)
        : Duration.zero;

    return Scaffold(
      appBar: AppBar(
        title: Text('مواقيت الصلاة والقبلة', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: _isDetecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.goldLight,
                    ),
                  )
                : const Icon(Icons.my_location_rounded, color: AppColors.goldLight),
            tooltip: 'تحديد موقعي تلقائياً',
            onPressed: _isDetecting ? null : _autoDetectLocation,
          ),
          IconButton(
            icon: const Icon(Icons.edit_location_alt_rounded, color: AppColors.goldLight),
            tooltip: 'تغيير المحافظة والمدينة',
            onPressed: _openLocationPicker,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : Stack(
              children: [
              Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                  const AlertHealthBanner(),
                  // Quick Governorate Switcher Banner
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.location_on_rounded, color: AppColors.gold, size: 20),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'المحافظة المحددة للمواقيت:',
                                      style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                    Text(
                                      _currentLocation.displayName,
                                      style: AppTypography.cairo(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? AppColors.goldLight : AppColors.primary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _openLocationPicker,
                          icon: const Icon(Icons.tune_rounded, size: 15),
                          label: Text(
                            'تغيير المحافظة',
                            style: AppTypography.cairo(fontSize: 11.5, fontWeight: FontWeight.bold),
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.gold,
                            backgroundColor: AppColors.gold.withValues(alpha: 0.1),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Top Hero Card: Next Prayer & Live Countdown
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      gradient: AppColors.islamicGradient,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.5), width: 1.5),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primaryDark.withValues(alpha: 0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // Hijri Date & Clickable Location Pill
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                hijri,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.cairo(
                                  fontSize: 13,
                                  color: AppColors.goldLight,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: InkWell(
                                onTap: _openLocationPicker,
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.location_on_rounded, color: AppColors.gold, size: 14),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          '${_currentLocation.shortDisplayName} ▾',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.cairo(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          nextIsTomorrow ? 'الصلاة القادمة (غداً)' : 'الصلاة القادمة',
                          style: AppTypography.cairo(
                            fontSize: 14,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nextPrayer?.nameArabic ?? 'الفَجْر',
                          style: AppTypography.cairo(
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                            color: AppColors.goldLight,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nextPrayer?.formattedTime ?? '',
                          style: AppTypography.cairo(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            'المتبقي: ${_formatCountdown(remaining)}',
                            style: AppTypography.cairo(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppColors.goldLight,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'الحساب: ${_currentLocation.methodName}',
                          textAlign: TextAlign.center,
                          style: AppTypography.cairo(
                            fontSize: 11,
                            color: AppColors.goldLight.withValues(alpha: 0.85),
                          ),
                        ),
                        if (_isOfflineEstimate) ...[
                          const SizedBox(height: 8),
                          Tooltip(
                            message:
                                'تعذّر الوصول إلى خدمة المواقيت، فحُسبت الأوقات على الجهاز. قد تختلف بدقائق عن التقويم الرسمي.',
                            child: InkWell(
                              key: const ValueKey('offline_estimate_badge'),
                              onTap: _isRefreshing ? null : _loadLocationAndPrayers,
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: AppColors.warning.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.warning.withValues(alpha: 0.6)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.cloud_off_rounded, size: 14, color: Colors.white),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        'أوقات تقريبية (دون اتصال) • اضغط للتحديث',
                                        maxLines: 2,
                                        textAlign: TextAlign.center,
                                        style: AppTypography.cairo(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Daily Prayer Times List
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _prayers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final p = _prayers[index];
                      final isNext = p.isNext;

                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        decoration: BoxDecoration(
                          color: isNext
                              ? AppColors.primary.withValues(alpha: isDark ? 0.3 : 0.1)
                              : (isDark ? AppColors.darkCard : Colors.white),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isNext ? AppColors.gold : AppColors.gold.withValues(alpha: 0.2),
                            width: isNext ? 1.8 : 1.0,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.03),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: (isNext ? AppColors.gold : AppColors.primary).withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      _getPrayerIcon(p.nameEnglish),
                                      color: isNext
                                          ? AppColors.gold
                                          : (isDark ? AppColors.goldLight : AppColors.primary),
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.nameArabic,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.cairo(
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.bold,
                                            color: isDark ? Colors.white : AppColors.textDark,
                                          ),
                                        ),
                                        Text(
                                          p.nameEnglish,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isNext)
                                  Container(
                                    margin: const EdgeInsets.only(left: 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.gold.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'القادمة',
                                      style: AppTypography.cairo(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? AppColors.goldLight : AppColors.goldDark,
                                      ),
                                    ),
                                  ),
                                Text(
                                  p.formattedTime,
                                  style: AppTypography.cairo(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.bold,
                                    color: isNext ? AppColors.gold : (isDark ? Colors.white : AppColors.primary),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  if (_ramadanMode &&
                      RamadanService.inSeason(
                        PrayerTimesService.nowInLocation(_currentLocation),
                        offsetDays: _hijriOffsetDays,
                      )) ...[
                    ImsakiyaEntryCard(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ImsakiyaScreen(),
                        ),
                      ).then((_) => _loadLocationAndPrayers()),
                    ),
                    const SizedBox(height: 16),
                  ],
                  // Qibla direction (live compass on phones with a sensor)
                  QiblaCompassCard(location: _currentLocation),
                  if (nightThirds != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkCard : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.nights_stay_rounded, color: AppColors.gold),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'أوقات قيام الليل الشرعية',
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
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.darkSurface : AppColors.parchment,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'منتصف الليل الشرعي',
                                        textAlign: TextAlign.center,
                                        style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _formatTimeArabic(nightThirds.midnight),
                                        style: AppTypography.cairo(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: isDark ? AppColors.goldLight : AppColors.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? AppColors.darkSurface : AppColors.parchment,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'بداية الثلث الأخير (السَّحَر)',
                                        textAlign: TextAlign.center,
                                        style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _formatTimeArabic(nightThirds.lastThirdStart),
                                        style: AppTypography.cairo(
                                          fontSize: 15,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.goldDark,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<int>(
                            isExpanded: true,
                            initialValue: _methodOverride,
                            decoration: InputDecoration(
                              labelText: 'طريقة حساب المواقيت الفقهية',
                              labelStyle: AppTypography.cairo(fontWeight: FontWeight.bold),
                              border: InputBorder.none,
                            ),
                            items: PrayerTimesService.availableCalculationMethods
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m.methodId,
                                    child: Text(
                                      m.nameArabic,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.cairo(fontSize: 13),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) async {
                              if (val == null) return;
                              final storage = await StorageService.getInstance();
                              await storage.setPrayerCalculationMethodOverride(val);
                              await _loadLocationAndPrayers();
                            },
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'مذهب حساب وقت العصر:',
                                  style: AppTypography.cairo(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Wrap(
                                spacing: 6,
                                children: [
                                  ChoiceChip(
                                    label: Text('الجمهور', style: AppTypography.cairo(fontSize: 11.5)),
                                    selected: !_hanafiAsr,
                                    selectedColor: AppColors.primary,
                                    labelStyle: TextStyle(
                                      color: !_hanafiAsr ? Colors.white : null,
                                    ),
                                    onSelected: (_) async {
                                      if (!_hanafiAsr) return;
                                      final storage = await StorageService.getInstance();
                                      await storage.setUseHanafiAsr(false);
                                      await _loadLocationAndPrayers();
                                    },
                                  ),
                                  ChoiceChip(
                                    label: Text('الحنفي', style: AppTypography.cairo(fontSize: 11.5)),
                                    selected: _hanafiAsr,
                                    selectedColor: AppColors.primary,
                                    labelStyle: TextStyle(
                                      color: _hanafiAsr ? Colors.white : null,
                                    ),
                                    onSelected: (_) async {
                                      if (_hanafiAsr) return;
                                      final storage = await StorageService.getInstance();
                                      await storage.setUseHanafiAsr(true);
                                      await _loadLocationAndPrayers();
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'تعديل التاريخ الهجري:',
                                  style: AppTypography.cairo(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.remove_circle_outline_rounded),
                                    onPressed: _hijriOffsetDays > -2
                                        ? () async {
                                            final next = _hijriOffsetDays - 1;
                                            final storage = await StorageService.getInstance();
                                            await storage.setHijriOffsetDays(next);
                                            if (mounted) {
                                              setState(() => _hijriOffsetDays = next);
                                            }
                                          }
                                        : null,
                                  ),
                                  Text(
                                    _hijriOffsetDays == 0
                                        ? 'تلقائي'
                                        : '${_hijriOffsetDays > 0 ? '+' : ''}${ArabicUtils.toArabicDigits(_hijriOffsetDays)} ي',
                                    style: AppTypography.cairo(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? AppColors.goldLight : AppColors.primary,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.add_circle_outline_rounded),
                                    onPressed: _hijriOffsetDays < 2
                                        ? () async {
                                            final next = _hijriOffsetDays + 1;
                                            final storage = await StorageService.getInstance();
                                            await storage.setHijriOffsetDays(next);
                                            if (mounted) {
                                              setState(() => _hijriOffsetDays = next);
                                            }
                                          }
                                        : null,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
            ),
                if (_isRefreshing)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      color: AppColors.gold,
                      backgroundColor: Colors.transparent,
                    ),
                  ),
              ],
            ),
    );
  }
}
