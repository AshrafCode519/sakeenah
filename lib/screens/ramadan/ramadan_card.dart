import 'package:flutter/material.dart';

import '../../core/services/ramadan_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// The Ramadan countdown on the home screen (suhoor, iftar, the first night,
/// Eid). Tapping it opens the imsakiya.
class RamadanHomeCard extends StatelessWidget {
  final RamadanStatus status;

  /// City wall-clock time the countdown is measured from.
  final DateTime cityNow;
  final VoidCallback onTap;

  const RamadanHomeCard({
    super.key,
    required this.status,
    required this.cityNow,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final target = status.target;
    final remaining = target?.difference(cityNow);
    final festive = status.phase == RamadanPhase.eid ||
        status.phase == RamadanPhase.eidEve;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Material(
        key: const ValueKey('ramadan_home_card'),
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Ink(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [AppColors.primary, AppColors.primaryDark],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.55)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    festive ? Icons.celebration_rounded : Icons.nightlight_round,
                    color: AppColors.gold,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          status.title,
                          key: const ValueKey('ramadan_card_title'),
                          style: AppTypography.cairo(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        if (status.subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            status.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.cairo(
                              fontSize: 12.5,
                              color: Colors.white70,
                              height: 1.5,
                            ),
                          ),
                        ],
                        if (remaining != null && status.targetLabel != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            children: [
                              Text(
                                status.targetLabel!,
                                style: AppTypography.cairo(
                                  fontSize: 13,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                RamadanService.formatCountdown(remaining),
                                key: const ValueKey('ramadan_card_countdown'),
                                style: AppTypography.cairo(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.goldLight,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_left_rounded,
                    color: Colors.white70,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The imsakiya entry on the prayers screen, shown from Sha'ban to Eid.
class ImsakiyaEntryCard extends StatelessWidget {
  final VoidCallback onTap;

  const ImsakiyaEntryCard({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      key: const ValueKey('imsakiya_entry'),
      color: isDark ? AppColors.darkCard : Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.calendar_month_rounded,
                color: AppColors.gold,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'إمساكية رمضان',
                      style: AppTypography.cairo(
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.goldLight : AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'الإمساك والإفطار لكل أيام الشهر، ومتابعة الصيام والتراويح',
                      style: AppTypography.cairo(
                        fontSize: 12.5,
                        color: isDark ? Colors.white70 : AppColors.textMuted,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_left_rounded,
                color: isDark ? Colors.white54 : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
