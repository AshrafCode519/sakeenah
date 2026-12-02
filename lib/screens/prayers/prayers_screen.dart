import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_colors.dart';
import '../../core/services/prayer_times_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/locations_data.dart';
import '../../models/location_model.dart';
import 'widgets/country_city_picker_dialog.dart';

class PrayersScreen extends StatefulWidget {
  const PrayersScreen({super.key});

  @override
  State<PrayersScreen> createState() => _PrayersScreenState();
}

class _PrayersScreenState extends State<PrayersScreen> {
  LocationModel _currentLocation = LocationsData.allLocations.first;
  List<PrayerTimeItem> _prayers = [];
  bool _isLoading = true;
  String _loadedDateKey = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadLocationAndPrayers();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now();
      final todayKey = '${now.year}-${now.month}-${now.day}';
      if (_loadedDateKey.isNotEmpty && todayKey != _loadedDateKey) {
        _loadLocationAndPrayers();
      } else if (_prayers.isNotEmpty) {
        setState(() {
          _prayers = PrayerTimesService.markNextPrayer(_prayers, referenceTime: now);
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadLocationAndPrayers() async {
    final storage = await StorageService.getInstance();
    final country = storage.selectedCountry;
    final city = storage.selectedCity;
    final governorate = storage.selectedGovernorate;
    final loc = LocationsData.getLocation(country, city, governorate);
    final now = DateTime.now();

    if (mounted) {
      setState(() {
        _currentLocation = loc;
        _isLoading = true;
      });
    }

    final times = await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
    if (mounted) {
      setState(() {
        _prayers = times;
        _loadedDateKey = '${now.year}-${now.month}-${now.day}';
        _isLoading = false;
      });
    }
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

  void _openLocationPicker() {
    showDialog(
      context: context,
      builder: (ctx) => CountryCityPickerDialog(
        currentLocation: _currentLocation,
        onLocationSelected: (newLoc) async {
          final now = DateTime.now();
          setState(() {
            _currentLocation = newLoc;
            _isLoading = true;
          });
          final times = await PrayerTimesService.fetchPrayerTimesWithFallback(newLoc);
          if (mounted) {
            setState(() {
              _prayers = times;
              _loadedDateKey = '${now.year}-${now.month}-${now.day}';
              _isLoading = false;
            });
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final now = DateTime.now();
    final hijri = PrayerTimesService.getApproximateHijriDate(now);
    final nextPrayer = _prayers.isNotEmpty
        ? _prayers.firstWhere((p) => p.isNext, orElse: () => _prayers.first)
        : null;
    final remaining = nextPrayer != null
        ? PrayerTimesService.timeUntilNextPrayer(nextPrayer, now)
        : Duration.zero;
    final qiblaDegrees = PrayerTimesService.getQiblaAngleDegrees(_currentLocation);
    final qiblaDirection = PrayerTimesService.getCompassDirectionArabic(qiblaDegrees);

    return Scaffold(
      appBar: AppBar(
        title: Text('مواقيت الصلاة والقبلة', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_location_alt_rounded, color: AppColors.goldLight),
            tooltip: 'تغيير المحافظة والمدينة',
            onPressed: _openLocationPicker,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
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
                                      style: GoogleFonts.cairo(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                    Text(
                                      _currentLocation.displayName,
                                      style: GoogleFonts.cairo(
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
                            style: GoogleFonts.cairo(fontSize: 11.5, fontWeight: FontWeight.bold),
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
                            Text(
                              hijri,
                              style: GoogleFonts.cairo(
                                fontSize: 13,
                                color: AppColors.goldLight,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            InkWell(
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
                                  children: [
                                    const Icon(Icons.location_on_rounded, color: AppColors.gold, size: 14),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${_currentLocation.shortDisplayName} ▾',
                                      style: GoogleFonts.cairo(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'الصلاة القادمة',
                          style: GoogleFonts.cairo(
                            fontSize: 14,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nextPrayer?.nameArabic ?? 'الفَجْر',
                          style: GoogleFonts.cairo(
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                            color: AppColors.goldLight,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          nextPrayer?.formattedTime ?? '',
                          style: GoogleFonts.cairo(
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
                            style: GoogleFonts.cairo(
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
                          style: GoogleFonts.cairo(
                            fontSize: 11,
                            color: AppColors.goldLight.withValues(alpha: 0.85),
                          ),
                        ),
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
                            Row(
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
                                const SizedBox(width: 14),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.nameArabic,
                                      style: GoogleFonts.cairo(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.white : AppColors.textDark,
                                      ),
                                    ),
                                    Text(
                                      p.nameEnglish,
                                      style: GoogleFonts.cairo(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                if (isNext)
                                  Container(
                                    margin: const EdgeInsets.only(left: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.gold.withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'الصلاة القادمة',
                                      style: GoogleFonts.cairo(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? AppColors.goldLight : AppColors.goldDark,
                                      ),
                                    ),
                                  ),
                                Text(
                                  p.formattedTime,
                                  style: GoogleFonts.cairo(
                                    fontSize: 16,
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
                  // Qibla Direction Compass Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkCard : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.explore_rounded, color: AppColors.gold, size: 24),
                            const SizedBox(width: 8),
                            Text(
                              'بوصلة اتجاه القبلة',
                              style: GoogleFonts.cairo(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.goldLight : AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Container(
                          width: 156,
                          height: 156,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.55), width: 2),
                            gradient: RadialGradient(
                              colors: [
                                AppColors.gold.withValues(alpha: 0.12),
                                Colors.transparent,
                              ],
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned(
                                top: 6,
                                child: Text(
                                  'ش',
                                  style: GoogleFonts.cairo(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.gold,
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 6,
                                child: Text(
                                  'ج',
                                  style: GoogleFonts.cairo(
                                    fontSize: 10,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 8,
                                child: Text(
                                  'ق',
                                  style: GoogleFonts.cairo(
                                    fontSize: 10,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 8,
                                child: Text(
                                  'غ',
                                  style: GoogleFonts.cairo(
                                    fontSize: 10,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                              Transform.rotate(
                                angle: qiblaDegrees * math.pi / 180.0,
                                child: Icon(
                                  Icons.navigation_rounded,
                                  size: 56,
                                  color: isDark ? AppColors.goldLight : AppColors.primaryLight,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'زاوية القبلة: ${ArabicUtils.toArabicDigits(qiblaDegrees.round())}° ($qiblaDirection) من الشمال الجغرافي',
                          style: GoogleFonts.cairo(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'الاتجاه نحو الكعبة المشرفة من مدينة ${_currentLocation.city}',
                          style: GoogleFonts.cairo(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
