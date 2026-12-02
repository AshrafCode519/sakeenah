import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';

class WirdRingsCard extends StatelessWidget {
  final bool morningDone;
  final bool eveningDone;
  final int quranPages;
  final int tasbihCount;
  final int streakDays;
  final int? khatmahPercent;
  final VoidCallback? onMorningTap;
  final VoidCallback? onEveningTap;
  final VoidCallback? onQuranTap;
  final VoidCallback? onTasbihTap;
  final VoidCallback? onKhatmahTap;

  const WirdRingsCard({
    super.key,
    required this.morningDone,
    required this.eveningDone,
    required this.quranPages,
    required this.tasbihCount,
    this.streakDays = 0,
    this.khatmahPercent,
    this.onMorningTap,
    this.onEveningTap,
    this.onQuranTap,
    this.onTasbihTap,
    this.onKhatmahTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    // Calculate total score: Morning (25%), Evening (25%), Quran pages (25% for 4 pages), Tasbih (25% for 100)
    double progress = 0;
    if (morningDone) progress += 0.25;
    if (eveningDone) progress += 0.25;
    progress += (quranPages / 4).clamp(0.0, 1.0) * 0.25;
    progress += (tasbihCount / 100).clamp(0.0, 1.0) * 0.25;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.gold.withValues(alpha: 0.3),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark ? Colors.black38 : AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.incomplete_circle_rounded, color: AppColors.gold, size: 22),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'حلقات الورد اليومي',
                        style: AppTypography.cairo(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (streakDays > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_fire_department_rounded,
                              size: 13, color: AppColors.goldDark),
                          const SizedBox(width: 3),
                          Text(
                            '${ArabicUtils.toArabicDigits(streakDays)} ي',
                            style: AppTypography.cairo(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.goldLight : AppColors.goldDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      '${ArabicUtils.toArabicDigits((progress * 100).round())}% مكتمل',
                      style: AppTypography.cairo(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryAccent,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 4 Ring Items in a Grid
          Row(
            children: [
              Expanded(
                child: _buildWirdItem(
                  context,
                  title: 'أذكار الصباح',
                  isDone: morningDone,
                  progressValue: morningDone ? 1.0 : 0.0,
                  icon: Icons.wb_sunny_rounded,
                  color: Colors.amber,
                  onTap: onMorningTap,
                ),
              ),
              Expanded(
                child: _buildWirdItem(
                  context,
                  title: 'أذكار المساء',
                  isDone: eveningDone,
                  progressValue: eveningDone ? 1.0 : 0.0,
                  icon: Icons.nightlight_round,
                  color: Colors.indigoAccent,
                  onTap: onEveningTap,
                ),
              ),
              Expanded(
                child: _buildWirdItem(
                  context,
                  title: 'ورد القرآن',
                  subtitle: '${ArabicUtils.toArabicDigits(quranPages)} / ٤ ص',
                  isDone: quranPages >= 4,
                  progressValue: (quranPages / 4).clamp(0.0, 1.0),
                  icon: Icons.menu_book_rounded,
                  color: AppColors.primaryAccent,
                  onTap: onQuranTap,
                ),
              ),
              Expanded(
                child: _buildWirdItem(
                  context,
                  title: 'التسبيح',
                  subtitle: '${ArabicUtils.toArabicDigits(tasbihCount)} / ١٠٠',
                  isDone: tasbihCount >= 100,
                  progressValue: (tasbihCount / 100).clamp(0.0, 1.0),
                  icon: Icons.fingerprint_rounded,
                  color: AppColors.gold,
                  onTap: onTasbihTap,
                ),
              ),
            ],
          ),
          if (onKhatmahTap != null) ...[
            const SizedBox(height: 14),
            InkWell(
              onTap: onKhatmahTap,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: isDark ? 0.14 : 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.auto_stories_rounded, size: 18, color: AppColors.gold),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              khatmahPercent != null
                                  ? 'خطة الختمة (${ArabicUtils.toArabicDigits(khatmahPercent!)}%) وسجل الالتزام'
                                  : 'مُخطّط الختمة الذكي وسجل الالتزام',
                              style: AppTypography.cairo(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isDark ? AppColors.goldLight : AppColors.primary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: AppColors.gold),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWirdItem(
    BuildContext context, {
    required String title,
    String? subtitle,
    required bool isDone,
    required double progressValue,
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 54,
                  height: 54,
                  child: CircularProgressIndicator(
                    value: progressValue,
                    strokeWidth: 3.5,
                    backgroundColor: isDark ? Colors.white10 : Colors.black12,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      isDone ? AppColors.success : color,
                    ),
                  ),
                ),
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: (isDone ? AppColors.success : color).withValues(alpha: 0.15),
                  ),
                  child: Icon(
                    isDone ? Icons.check_rounded : icon,
                    size: 20,
                    color: isDone ? AppColors.success : color,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.cairo(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : AppColors.textDark,
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: AppTypography.cairo(
                  fontSize: 10,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
