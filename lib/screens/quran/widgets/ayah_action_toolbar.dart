import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../models/ayah_model.dart';
import '../../../models/surah_model.dart';
import '../../../core/utils/arabic_numbers.dart';

class AyahActionToolbar extends StatelessWidget {
  final AyahModel ayah;
  final SurahModel surah;
  final bool isPlaying;
  final bool isBookmarked;
  final VoidCallback onPlay;
  final VoidCallback onTafseer;
  final VoidCallback onBookmark;
  final VoidCallback? onAddBookmarkTag;
  final VoidCallback onShareCard;
  final VoidCallback onCopy;
  final VoidCallback onClose;

  const AyahActionToolbar({
    super.key,
    required this.ayah,
    required this.surah,
    required this.isPlaying,
    required this.isBookmarked,
    required this.onPlay,
    required this.onTafseer,
    required this.onBookmark,
    this.onAddBookmarkTag,
    required this.onShareCard,
    required this.onCopy,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      decoration: BoxDecoration(
        gradient: AppColors.islamicGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12, right: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'سورة ${surah.name} : آية ${ArabicUtils.toArabicDigits(ayah.numberInSurah)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.cairo(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.goldLight,
                            ),
                          ),
                        ),
                      ),
                      if (isBookmarked) ...[
                        const SizedBox(width: 6),
                        const Icon(Icons.bookmark_rounded, color: Colors.redAccent, size: 15),
                        Text(
                          'موضع الفاصل',
                          style: AppTypography.cairo(fontSize: 10.5, color: Colors.white70),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: onClose,
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white24, height: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 6, right: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildActionButton(
                  icon: Icons.menu_book_rounded,
                  label: 'التفسير',
                  color: AppColors.goldLight,
                  onTap: onTafseer,
                ),
                _buildActionButton(
                  icon: isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  label: isPlaying ? 'إيقاف' : 'تلاوة',
                  color: isPlaying ? Colors.amber : Colors.white,
                  onTap: onPlay,
                ),
                _buildActionButton(
                  icon: isBookmarked ? Icons.bookmark_added_rounded : Icons.bookmark_border_rounded,
                  label: 'ختمة',
                  color: isBookmarked ? Colors.redAccent : Colors.white,
                  onTap: onBookmark,
                ),
                if (onAddBookmarkTag != null)
                  _buildActionButton(
                    icon: Icons.bookmarks_outlined,
                    label: 'وسم',
                    color: Colors.white,
                    onTap: onAddBookmarkTag!,
                  ),
                _buildActionButton(
                  icon: Icons.style_rounded,
                  label: 'بطاقة',
                  color: Colors.white,
                  onTap: onShareCard,
                ),
                _buildActionButton(
                  icon: Icons.copy_rounded,
                  label: 'نسخ',
                  color: Colors.white,
                  onTap: onCopy,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: AppTypography.cairo(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
