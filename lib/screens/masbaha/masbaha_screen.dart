import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/islamic_patterns.dart';
import '../../data/athkar_data.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/services/home_widget_service.dart';
import '../../core/services/storage_service.dart';
import '../widgets/tab_reactivation.dart';

class MasbahaScreen extends StatefulWidget {
  const MasbahaScreen({super.key});

  @override
  State<MasbahaScreen> createState() => _MasbahaScreenState();
}

class _MasbahaScreenState extends State<MasbahaScreen>
    with SingleTickerProviderStateMixin, TabReactivation<MasbahaScreen> {
  int _counter = 0;
  int _target = 33;
  int _roundCount = 0;
  int _dailyTotal = 0;
  int _lifetimeTotal = 0;
  String _selectedDhikr = AthkarData.tasbihPresets[0];
  bool _vibrationEnabled = true;

  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.94).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _loadStoredCounts();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  /// Today's totals start again on a new day while the tab stays alive.
  @override
  void onTabShownAgain() => _loadStoredCounts();

  Future<void> _loadStoredCounts() async {
    await HomeWidgetService.syncDhikrFromWidgets();
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    setState(() {
      _dailyTotal = storage.dailyTasbihCount;
      _lifetimeTotal = storage.totalTasbihCount;
      _counter = storage.masbahaCurrentCounter;
      _roundCount = storage.masbahaRoundCount;
      _target = storage.masbahaTarget;
      _vibrationEnabled = storage.masbahaVibration;
      final savedDhikr = storage.masbahaDhikr;
      if (savedDhikr != null && savedDhikr.isNotEmpty) {
        _selectedDhikr = savedDhikr;
      }
      if (_target > 0 && _counter >= _target) {
        _counter = 0;
      }
    });
  }

  Future<void> _saveMasbahaState() async {
    final storage = await StorageService.getInstance();
    await storage.saveMasbahaState(
      counter: _counter,
      roundCount: _roundCount,
      target: _target,
      dhikr: _selectedDhikr,
      vibration: _vibrationEnabled,
    );
    await HomeWidgetService.syncFromApp();
  }

  Future<void> _onTapMasbaha() async {
    _pulseController.forward().then((_) {
      if (mounted) {
        _pulseController.reverse();
      }
    });
    if (_vibrationEnabled) {
      HapticFeedback.mediumImpact();
    }

    setState(() {
      _counter++;
      _dailyTotal++;
      _lifetimeTotal++;

      if (_target > 0 && _counter >= _target) {
        _counter = 0;
        _roundCount++;
        if (_vibrationEnabled) {
          HapticFeedback.vibrate();
        }
      }
    });

    final storage = await StorageService.getInstance();
    await storage.incrementTasbih();
    await _saveMasbahaState();
  }

  /// Takes back one tap. At the start of a round it goes back into the
  /// round just completed.
  Future<void> _undoLastTap() async {
    if (_counter == 0 && !(_target > 0 && _roundCount > 0)) return;
    setState(() {
      if (_counter > 0) {
        _counter--;
      } else {
        _roundCount--;
        _counter = _target - 1;
      }
      if (_dailyTotal > 0) _dailyTotal--;
      if (_lifetimeTotal > 0) _lifetimeTotal--;
    });
    if (_vibrationEnabled) HapticFeedback.selectionClick();
    final storage = await StorageService.getInstance();
    await storage.decrementTasbih();
    await _saveMasbahaState();
  }

  /// Changes the dhikr, the target or resets, all of which start the count
  /// again. When there was a count, a snack bar offers to bring it back.
  void _restartCount(String message, void Function() change) {
    final previous = (
      counter: _counter,
      target: _target,
      dhikr: _selectedDhikr,
    );
    setState(() {
      change();
      _counter = 0;
    });
    _saveMasbahaState();
    if (previous.counter == 0) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '$message (كان العدد ${ArabicUtils.toArabicDigits(previous.counter)})',
          style: AppTypography.cairo(),
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              _counter = previous.counter;
              _target = previous.target;
              _selectedDhikr = previous.dhikr;
            });
            _saveMasbahaState();
          },
        ),
      ),
    );
  }

  void _resetCurrent() {
    _restartCount('تم تصفير العداد', () {});
  }

  Future<void> _showCustomDhikrDialog() async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => const _CustomDhikrDialog(),
    );
    if (result != null && result.isNotEmpty && mounted) {
      _restartCount('بدأ العدّ للذكر الجديد', () => _selectedDhikr = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progress = _target > 0 ? (_counter / _target).clamp(0.0, 1.0) : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text('السبحة الرقمية الذكية', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(_vibrationEnabled ? Icons.vibration_rounded : Icons.smartphone_rounded),
            tooltip: _vibrationEnabled ? 'تعطيل الاهتزاز' : 'تفعيل الاهتزاز',
            onPressed: () {
              setState(() {
                _vibrationEnabled = !_vibrationEnabled;
              });
              _saveMasbahaState();
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تصفير العداد الحالي',
            onPressed: _resetCurrent,
          ),
        ],
      ),
      body: Stack(
        children: [
          // Background Arabesque Motif
          Positioned.fill(
            child: CustomPaint(
              painter: ArabesqueBackgroundPainter(
                primaryColor: AppColors.gold,
                opacity: isDark ? 0.03 : 0.05,
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final compactHeight = constraints.maxHeight < 560;
              final dialSize =
                  (constraints.maxWidth < 360 || compactHeight) ? 205.0 : 244.0;
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          const SizedBox(height: 12),
                          // Dhikr Selector Bar
                          Container(
                            margin: const EdgeInsets.symmetric(horizontal: 16),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkCard : Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                  color: AppColors.gold.withValues(alpha: 0.3)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.format_quote_rounded,
                                    color: AppColors.gold, size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _selectedDhikr,
                                    style: AppTypography.amiri(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? AppColors.goldLight
                                          : AppColors.primary,
                                    ),
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  icon: const Icon(
                                      Icons.arrow_drop_down_circle_outlined,
                                      color: AppColors.gold),
                                  tooltip: 'اختر الذكر',
                                  onSelected: (val) {
                                    if (val == '__custom__') {
                                      _showCustomDhikrDialog();
                                    } else if (val != _selectedDhikr) {
                                      _restartCount(
                                        'بدأ العدّ للذكر الجديد',
                                        () => _selectedDhikr = val,
                                      );
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    ...AthkarData.tasbihPresets.map(
                                      (preset) => PopupMenuItem(
                                        value: preset,
                                        child: Text(preset,
                                            style:
                                                AppTypography.amiri(fontSize: 16)),
                                      ),
                                    ),
                                    const PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: '__custom__',
                                      child: Row(
                                        children: [
                                          const Icon(Icons.edit_note_rounded,
                                              color: AppColors.primary),
                                          const SizedBox(width: 8),
                                          Text('كتابة ذكر مخصص...',
                                              style: AppTypography.cairo()),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Target Selector Chips (33, 99, 100, Free)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                _buildTargetChip(33, '٣٣ مرة'),
                                _buildTargetChip(99, '٩٩ مرة'),
                                _buildTargetChip(100, '١٠٠ مرة'),
                                _buildTargetChip(0, 'حر مفتوح'),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Grand Interactive Tasbih Center Clicker
                      GestureDetector(
                        onTap: _onTapMasbaha,
                        child: ScaleTransition(
                          scale: _scaleAnimation,
                          child: Container(
                            width: dialSize,
                            height: dialSize,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: AppColors.islamicGradient,
                              border: Border.all(color: AppColors.gold, width: 3),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primaryDark
                                      .withValues(alpha: 0.5),
                                  blurRadius: 28,
                                  spreadRadius: 4,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                // Circular Progress Arc
                                if (_target > 0)
                                  SizedBox(
                                    width: dialSize - 14,
                                    height: dialSize - 14,
                                    child: CircularProgressIndicator(
                                      value: progress,
                                      strokeWidth: 6,
                                      backgroundColor: Colors.white12,
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                              AppColors.gold),
                                    ),
                                  ),
                                // Inner Content
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      ArabicUtils.toArabicDigits(_counter),
                                      style: AppTypography.cairo(
                                        fontSize: compactHeight ? 50 : 60,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.goldLight,
                                        height: 1.1,
                                      ),
                                    ),
                                    if (_target > 0)
                                      Text(
                                        'الهدف: ${ArabicUtils.toArabicDigits(_target)}',
                                        style: AppTypography.cairo(
                                          fontSize: 13.5,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    const SizedBox(height: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 4),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.12),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Text(
                                        'انقر للتسبيح',
                                        style: AppTypography.cairo(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        key: const ValueKey('masbaha_undo_tap'),
                        onPressed: (_counter > 0 || (_target > 0 && _roundCount > 0))
                            ? _undoLastTap
                            : null,
                        icon: const Icon(Icons.exposure_minus_1_rounded, size: 18),
                        label: Text(
                          'تراجع عن نقرة',
                          style: AppTypography.cairo(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // Statistics Footer Cards (Rounds, Today's total, Lifetime)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? AppColors.darkCard : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: AppColors.gold.withValues(alpha: 0.25)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _buildStatCol('الدورات المكتملة',
                                  ArabicUtils.toArabicDigits(_roundCount)),
                            ),
                            Container(
                                height: 36,
                                width: 1,
                                color: Colors.grey.withValues(alpha: 0.3)),
                            Expanded(
                              child: _buildStatCol('تسبيح اليوم',
                                  ArabicUtils.toArabicDigits(_dailyTotal)),
                            ),
                            Container(
                                height: 36,
                                width: 1,
                                color: Colors.grey.withValues(alpha: 0.3)),
                            Expanded(
                              child: _buildStatCol('المجموع الكلي',
                                  ArabicUtils.toArabicDigits(_lifetimeTotal)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTargetChip(int targetValue, String label) {
    final isSelected = _target == targetValue;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ChoiceChip(
      label: Text(
        label,
        style: AppTypography.cairo(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          color: isSelected
              ? Colors.white
              : (isDark ? Colors.white70 : AppColors.textDark),
        ),
      ),
      selected: isSelected,
      selectedColor: AppColors.primary,
      onSelected: (_) {
        if (isSelected) return;
        _restartCount('تغيّر الهدف وبدأ العدّ من جديد', () => _target = targetValue);
      },
    );
  }

  Widget _buildStatCol(String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppTypography.cairo(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: isDark ? AppColors.goldLight : AppColors.primary,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: AppTypography.cairo(
            fontSize: 10.5,
            color: AppColors.textMuted,
          ),
        ),
      ],
    );
  }
}

class _CustomDhikrDialog extends StatefulWidget {
  const _CustomDhikrDialog();

  @override
  State<_CustomDhikrDialog> createState() => _CustomDhikrDialogState();
}

class _CustomDhikrDialogState extends State<_CustomDhikrDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('ذكر مخصص', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: 'اكتب الذكر هنا...',
          hintStyle: AppTypography.cairo(),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      actions: [
        TextButton(
          child: Text('إلغاء', style: AppTypography.cairo()),
          onPressed: () => Navigator.pop(context),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          child: Text('تأكيد', style: AppTypography.cairo(color: Colors.white)),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
        ),
      ],
    );
  }
}
