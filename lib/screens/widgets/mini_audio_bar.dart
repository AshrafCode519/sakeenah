import 'package:flutter/material.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/quran_data.dart';

class MiniAudioBar extends StatelessWidget {
  final VoidCallback? onJumpToPlayingAyah;

  const MiniAudioBar({super.key, this.onJumpToPlayingAyah});

  @override
  Widget build(BuildContext context) {
    final audio = QuranAudioService();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<int?>(
      valueListenable: audio.currentAyahPlaying,
      builder: (context, activeGlobal, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: audio.activeStreamTitle,
          builder: (context, streamTitle, _) {
            if (activeGlobal == null && streamTitle == null) {
              return const SizedBox.shrink();
            }

            final isStream = streamTitle != null;
            String headline;
            String subline;
            if (isStream) {
              headline = streamTitle;
              subline = audio.isLiveRadioPlaying.value
                  ? 'بث إذاعي مباشر من القاهرة'
                  : 'تسجيلات الإذاعة المصرية الكاملة';
            } else {
              final ref =
                  Quran15LinesService.getSurahAndAyahFromGlobal(activeGlobal!);
              final surah =
                  QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
              headline =
                  'سورة ${surah.name} • آية ${ArabicUtils.toArabicDigits(ref.ayahNumberInSurah)}';
              subline = QuranAudioService.availableReciters[audio.selectedReciter] ??
                  'تلاوة متصلة';
            }

            return SafeArea(
              top: false,
              left: false,
              right: false,
              child: Container(
                margin: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  gradient: isDark
                      ? const LinearGradient(
                          colors: [Color(0xFF17362A), Color(0xFF0E231B)],
                        )
                      : AppColors.islamicGradient,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.55),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: isStream ? null : onJumpToPlayingAyah,
                        borderRadius: BorderRadius.circular(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              headline,
                              style: AppTypography.cairo(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: AppColors.goldLight,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              subline,
                              style: AppTypography.cairo(
                                fontSize: 10.5,
                                color: Colors.white70,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (!isStream) ...[
                      ValueListenableBuilder<bool>(
                        valueListenable: audio.isContinuousMode,
                        builder: (_, continuous, _) => IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                              width: 30, height: 32),
                          tooltip:
                              continuous ? 'تشغيل متواصل مفعّل' : 'آية واحدة فقط',
                          icon: Icon(
                            continuous
                                ? Icons.playlist_play_rounded
                                : Icons.looks_one_outlined,
                            color: continuous
                                ? AppColors.goldLight
                                : Colors.white54,
                            size: 19,
                          ),
                          onPressed: () =>
                              audio.setContinuousMode(!continuous),
                        ),
                      ),
                      ValueListenableBuilder<int>(
                        valueListenable: audio.ayahRepeatTarget,
                        builder: (_, repeat, _) => InkWell(
                          onTap: () {
                            const cycle = [1, 2, 3, 5];
                            final next = cycle[
                                (cycle.indexOf(repeat) + 1) % cycle.length];
                            audio.setAyahRepeatTarget(next);
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 3),
                            decoration: BoxDecoration(
                              color: repeat > 1
                                  ? AppColors.gold.withValues(alpha: 0.25)
                                  : Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '×${ArabicUtils.toArabicDigits(repeat)}',
                              style: AppTypography.cairo(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: repeat > 1
                                    ? AppColors.goldLight
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      ValueListenableBuilder<double>(
                        valueListenable: audio.playbackSpeed,
                        builder: (_, speed, _) => InkWell(
                          onTap: () {
                            const speeds = [1.0, 1.25, 1.5, 0.75];
                            final idx = speeds
                                .indexWhere((s) => (s - speed).abs() < 0.05);
                            final next = speeds[(idx + 1) % speeds.length];
                            audio.setPlaybackSpeed(next);
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${speed}x',
                              style: AppTypography.cairo(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 28, height: 32),
                        tooltip: 'الآية السابقة',
                        icon: const Icon(Icons.skip_next_rounded,
                            color: Colors.white, size: 20),
                        onPressed: audio.playPreviousAyah,
                      ),
                    ],
                    ValueListenableBuilder<bool>(
                      valueListenable: audio.isPlaying,
                      builder: (_, playing, _) => IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 32, height: 32),
                        tooltip: playing ? 'إيقاف مؤقت' : 'استئناف',
                        icon: Icon(
                          playing
                              ? Icons.pause_circle_filled_rounded
                              : Icons.play_circle_fill_rounded,
                          color: AppColors.goldLight,
                          size: 26,
                        ),
                        onPressed: playing ? audio.pause : audio.resume,
                      ),
                    ),
                    if (!isStream)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints.tightFor(width: 28, height: 32),
                        tooltip: 'الآية التالية',
                        icon: const Icon(Icons.skip_previous_rounded,
                            color: Colors.white, size: 20),
                        onPressed: audio.playNextAyah,
                      ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints.tightFor(width: 28, height: 32),
                      tooltip: 'إيقاف',
                      icon: const Icon(Icons.close_rounded,
                          color: Colors.white70, size: 19),
                      onPressed: audio.stop,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
