import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/islamic_patterns.dart';
import '../../core/services/prayer_times_service.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../models/ayah_model.dart';
import '../../models/location_model.dart';
import '../../data/quran_data.dart';

class IslamicHeaderCard extends StatelessWidget {
  final VoidCallback? onAyahTap;
  final VoidCallback? onBookmarkResume;
  final int bookmarkSurahNumber;
  final int bookmarkAyahNumber;
  final int hijriOffsetDays;
  final LocationModel? location;
  final PrayerTimeItem? nextPrayerOverride;

  /// Today's times, so the Hijri date turns over at Maghrib.
  final List<PrayerTimeItem>? todayPrayers;

  /// The verse shown under "آية اليوم"; Ar-Ra'd 13:28 when not given.
  final AyahModel? dailyAyah;

  const IslamicHeaderCard({
    super.key,
    this.onAyahTap,
    this.onBookmarkResume,
    this.bookmarkSurahNumber = 1,
    this.bookmarkAyahNumber = 1,
    this.hijriOffsetDays = 0,
    this.location,
    this.nextPrayerOverride,
    this.todayPrayers,
    this.dailyAyah,
  });

  @override
  Widget build(BuildContext context) {
    final now = location != null
        ? PrayerTimesService.nowInLocation(location!)
        : DateTime.now();
    final prayers = todayPrayers ??
        PrayerTimesService.getTodayPrayerTimes(location: location, date: now);
    final nextPrayer = nextPrayerOverride ??
        PrayerTimesService.upcomingPrayer(prayers, now)!;
    final hijriDate = PrayerTimesService.hijriDateLabel(
      now,
      offsetDays: hijriOffsetDays,
      todayPrayers: prayers,
    );
    final ayah = dailyAyah ?? QuranData.dailyHeartTranquilityAyah;
    final ayahSurahName = QuranData
        .allSurahs[(ayah.surahNumber - 1).clamp(0, 113)]
        .name;

    final surahName = QuranData.allSurahs.firstWhere(
      (s) => s.number == bookmarkSurahNumber,
      orElse: () => QuranData.allSurahs.first,
    ).name;

    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.islamicGradient,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.4), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryDark.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Islamic Geometric Arabesque Background
            Positioned.fill(
              child: CustomPaint(
                painter: ArabesqueBackgroundPainter(
                  primaryColor: AppColors.gold,
                  opacity: 0.08,
                ),
              ),
            ),
            // Header Content
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Row: Islamic Date & Crescent motif
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        // The next-prayer pill keeps its natural width; on narrow
                        // screens or with large system text the star is dropped
                        // so the date row never overflows.
                        child: LayoutBuilder(
                          builder: (context, constraints) => Row(
                          children: [
                            if (constraints.maxWidth >= 72) ...[
                              SizedBox(
                                width: 24,
                                height: 24,
                                child: CustomPaint(
                                  painter: IslamicStarPainter(color: AppColors.gold, strokeWidth: 1.2),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                hijriDate,
                                style: AppTypography.cairo(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.goldLight,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.access_time_rounded, color: AppColors.goldLight, size: 14),
                            const SizedBox(width: 5),
                            Text(
                              '${nextPrayer.nameArabic} : ${nextPrayer.formattedTime}',
                              style: AppTypography.cairo(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  // Centered Daily Verse (آية اليوم)
                  InkWell(
                    onTap: onAyahTap,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.auto_awesome, color: AppColors.gold, size: 16),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'آية اليوم وتدبّرها',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.cairo(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.goldLight,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(Icons.auto_awesome, color: AppColors.gold, size: 16),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '﴿ ${ayah.text.trim()} ﴾',
                            key: const ValueKey('daily_ayah_text'),
                            textAlign: TextAlign.center,
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.quran(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              height: 1.8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'سورة $ayahSurahName - آية ${ArabicUtils.toArabicDigits(ayah.numberInSurah)}',
                            key: const ValueKey('daily_ayah_reference'),
                            style: AppTypography.cairo(
                              fontSize: 11,
                              color: AppColors.goldLight.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Bottom Bookmark Resume Bar (تابع من حيث توقفت)
                  InkWell(
                    onTap: onBookmarkResume,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        gradient: AppColors.goldGradient,
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.gold.withValues(alpha: 0.3),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.bookmark_rounded, color: AppColors.primaryDark, size: 22),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'موضع القراءة الحالي',
                                        style: AppTypography.cairo(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primaryDark.withValues(alpha: 0.8),
                                        ),
                                      ),
                                      Text(
                                        'سورة $surahName • آية ${ArabicUtils.toArabicDigits(bookmarkAyahNumber)}',
                                        style: AppTypography.cairo(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppColors.primaryDark,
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
                          const SizedBox(width: 8),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'متابعة الورد',
                                style: AppTypography.cairo(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.primaryDark, size: 14),
                            ],
                          ),
                        ],
                      ),
                    ),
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
