import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/desktop_window_service.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/quran_data.dart';
import '../../models/app_update_info.dart';

/// Sleek Islamic Emerald & Gold custom desktop window title bar for Windows.
class DesktopTitleBar extends StatefulWidget {
  static const double barHeight = 40;

  final VoidCallback onToggleTheme;
  final VoidCallback onOpenKhatmah;
  final VoidCallback onOpenSettings;

  const DesktopTitleBar({
    super.key,
    required this.onToggleTheme,
    required this.onOpenKhatmah,
    required this.onOpenSettings,
  });

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar> {
  static const double _barHeight = DesktopTitleBar.barHeight;
  Offset? _pointerDownPos;

  void _handlePointerDown(PointerDownEvent event) {
    if (event.buttons == kPrimaryMouseButton) {
      _pointerDownPos = event.position;
    } else {
      _pointerDownPos = null;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final start = _pointerDownPos;
    if (start == null) return;
    if ((event.position - start).distance > 3.0) {
      _pointerDownPos = null;
      DesktopWindowService.startDragging();
    }
  }

  void _handlePointerUpOrCancel() {
    _pointerDownPos = null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Directionality(
      // Keep caption buttons on the physical top-right and branding on top-left
      // to match native Windows desktop ergonomics.
      textDirection: TextDirection.ltr,
      child: Container(
        height: _barHeight,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: isDark
                ? const [
                    Color(0xFF040E0A),
                    Color(0xFF091B15),
                    Color(0xFF0E261E),
                  ]
                : const [
                    Color(0xFF072119),
                    Color(0xFF0F382C),
                    Color(0xFF144B3B),
                  ],
          ),
          border: Border(
            bottom: BorderSide(
              color: AppColors.gold.withValues(alpha: isDark ? 0.28 : 0.42),
              width: 1,
            ),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final showTagline = maxW >= 580;
            final showAudioPill = maxW >= 780;
            final showQuickActions = maxW >= 400;

            return Row(
              children: [
                // Brand badge + draggable area
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: _handlePointerDown,
                    onPointerMove: _handlePointerMove,
                    onPointerUp: (_) => _handlePointerUpOrCancel(),
                    onPointerCancel: (_) => _handlePointerUpOrCancel(),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onDoubleTap: DesktopWindowService.toggleMaximize,
                      onSecondaryTapUp: (_) =>
                          DesktopWindowService.showSystemMenu(),
                      child: SizedBox(
                        height: _barHeight,
                        child: Row(
                          children: [
                            const SizedBox(width: 12),
                            Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(
                                  color: AppColors.gold.withValues(alpha: 0.65),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        AppColors.gold.withValues(alpha: 0.18),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Image.asset(
                                  'assets/icons/app_icon.png',
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Center(
                                    child: Icon(
                                      Icons.spa_rounded,
                                      color: AppColors.goldLight,
                                      size: 15,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'سَكِينة',
                                    style: AppTypography.amiri(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.goldLight,
                                      height: 1.05,
                                    ),
                                  ),
                                  if (showTagline) ...[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      child: Container(
                                        width: 4,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: AppColors.gold
                                              .withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'القرآن الكريم والأذكار',
                                      style: AppTypography.cairo(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.goldLight
                                            .withValues(alpha: 0.72),
                                        height: 1.1,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const Spacer(),
                            if (showAudioPill) const _TitleBarAudioStatusPill(),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Quick app controls (always accessible from any tab/screen)
                if (showQuickActions) ...[
                  _BarActionButton(
                    icon: Icons.auto_stories_outlined,
                    tooltip: 'مخطط الختمة (Ctrl+K)',
                    onTap: widget.onOpenKhatmah,
                  ),
                  _BarActionButton(
                    icon: isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    tooltip: isDark ? 'الوضع النهاري' : 'الوضع الليلي',
                    onTap: widget.onToggleTheme,
                  ),
                  ValueListenableBuilder<AppUpdateInfo?>(
                    valueListenable: DesktopWindowService.availableUpdate,
                    builder: (_, update, _) => _BarActionButton(
                      icon: Icons.settings_outlined,
                      tooltip: update != null
                          ? 'الإعدادات • يتوفر تحديث (${update.version})'
                          : 'الإعدادات',
                      showBadge: update != null,
                      onTap: widget.onOpenSettings,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Container(
                      width: 1,
                      height: 16,
                      color: AppColors.gold.withValues(alpha: 0.28),
                    ),
                  ),
                ],

                // Standard Windows caption controls: Minimize | Maximize/Restore | Close
                _WindowCaptionButton(
                  icon: Icons.horizontal_rule_rounded,
                  iconSize: 15,
                  tooltip: 'تصغير',
                  onTap: DesktopWindowService.minimize,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: DesktopWindowService.isMaximized,
                  builder: (_, maximized, _) => _WindowCaptionButton(
                    icon: maximized
                        ? Icons.filter_none_rounded
                        : Icons.crop_square_rounded,
                    iconSize: maximized ? 13 : 15,
                    tooltip: maximized ? 'استعادة الحجم' : 'تكبير',
                    onTap: DesktopWindowService.toggleMaximize,
                  ),
                ),
                _WindowCaptionButton(
                  icon: Icons.close_rounded,
                  iconSize: 16,
                  tooltip: 'إغلاق',
                  isClose: true,
                  onTap: DesktopWindowService.close,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TitleBarAudioStatusPill extends StatelessWidget {
  const _TitleBarAudioStatusPill();

  @override
  Widget build(BuildContext context) {
    final audio = QuranAudioService();
    return ValueListenableBuilder<int?>(
      valueListenable: audio.currentAyahPlaying,
      builder: (_, activeAyah, _) {
        return ValueListenableBuilder<String?>(
          valueListenable: audio.activeStreamTitle,
          builder: (_, streamTitle, _) {
            if (activeAyah == null && streamTitle == null) {
              return const SizedBox.shrink();
            }

            final String label;
            if (streamTitle != null) {
              label = streamTitle;
            } else {
              final ref =
                  Quran15LinesService.getSurahAndAyahFromGlobal(activeAyah!);
              final surah =
                  QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
              label =
                  'سورة ${surah.name} • ${ArabicUtils.toArabicDigits(ref.ayahNumberInSurah)}';
            }

            return IgnorePointer(
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 230),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.35),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.graphic_eq_rounded,
                        size: 13,
                        color: AppColors.goldLight,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          style: AppTypography.cairo(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.goldLight,
                            height: 1.1,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _BarActionButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool showBadge;

  const _BarActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.showBadge = false,
  });

  @override
  State<_BarActionButton> createState() => _BarActionButtonState();
}

class _BarActionButtonState extends State<_BarActionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 450),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 30,
            height: 28,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              color: _hovered
                  ? AppColors.gold.withValues(alpha: 0.18)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    widget.icon,
                    size: 16,
                    color: _hovered
                        ? AppColors.goldLight
                        : AppColors.goldLight.withValues(alpha: 0.85),
                  ),
                  if (widget.showBadge)
                    const Positioned(
                      top: -2,
                      right: -2,
                      child: CircleAvatar(
                        radius: 3.8,
                        backgroundColor: AppColors.primaryAccent,
                      ),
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

class _WindowCaptionButton extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final VoidCallback onTap;
  final bool isClose;

  const _WindowCaptionButton({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onTap,
    this.isClose = false,
  });

  @override
  State<_WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<_WindowCaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final hoverBg = widget.isClose
        ? const Color(0xFFE81123)
        : Colors.white.withValues(alpha: 0.12);

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 550),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 44,
            height: double.infinity,
            color: _hovered ? hoverBg : Colors.transparent,
            child: Center(
              child: Icon(
                widget.icon,
                size: widget.iconSize,
                color: (_hovered && widget.isClose)
                    ? Colors.white
                    : AppColors.goldLight.withValues(alpha: _hovered ? 1.0 : 0.86),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
