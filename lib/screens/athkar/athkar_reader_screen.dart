import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/app_colors.dart';
import '../../models/dhikr_model.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../core/services/storage_service.dart';

class AthkarReaderScreen extends StatefulWidget {
  final String title;
  final List<DhikrModel> athkarList;
  final String categoryKey; // 'morning', 'evening', etc.

  const AthkarReaderScreen({
    super.key,
    required this.title,
    required this.athkarList,
    required this.categoryKey,
  });

  @override
  State<AthkarReaderScreen> createState() => _AthkarReaderScreenState();
}

class _AthkarReaderScreenState extends State<AthkarReaderScreen> {
  late List<DhikrModel> _list;

  @override
  void initState() {
    super.initState();
    _list = widget.athkarList
        .map((d) => DhikrModel(
              id: d.id,
              category: d.category,
              categoryArabic: d.categoryArabic,
              text: d.text,
              targetCount: d.targetCount,
              currentCount: d.currentCount,
              benefit: d.benefit,
              source: d.source,
            ))
        .toList();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final storage = await StorageService.getInstance();
    final saved = storage.getAthkarProgress(widget.categoryKey);
    if (!mounted || saved.isEmpty) return;
    setState(() {
      for (final d in _list) {
        final count = saved[d.id];
        if (count != null) {
          d.currentCount = count.clamp(0, d.targetCount);
        }
      }
    });
  }

  Future<void> _persistProgress() async {
    final storage = await StorageService.getInstance();
    final map = <String, int>{
      for (final d in _list) d.id: d.currentCount,
    };
    await storage.saveAthkarProgress(widget.categoryKey, map);
    final allDone = _list.every((d) => d.isCompleted);
    if (widget.categoryKey == 'morning') {
      await storage.setMorningWirdDone(allDone);
    } else if (widget.categoryKey == 'evening') {
      await storage.setEveningWirdDone(allDone);
    }
  }

  void _incrementDhikr(int index) async {
    HapticFeedback.lightImpact();
    setState(() {
      _list[index].increment();
    });

    await _persistProgress();

    // Check if all are completed
    final allDone = _list.every((d) => d.isCompleted);
    if (allDone && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'هنيئاً لك! أتممت ${widget.title} وكتب الله لك الأجر والحفظ.',
            style: AppTypography.cairo(fontWeight: FontWeight.bold),
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _decrementDhikr(DhikrModel dhikr) {
    HapticFeedback.selectionClick();
    setState(dhikr.decrement);
    _persistProgress();
  }

  Future<void> _resetAll() async {
    if (_list.every((d) => d.currentCount == 0)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تصفير كل العدادات؟', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        content: Text(
          'سيعود عدّ كل أذكار "${widget.title}" إلى الصفر.',
          style: AppTypography.cairo(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إلغاء', style: AppTypography.cairo()),
          ),
          ElevatedButton(
            key: const ValueKey('confirm_reset_athkar'),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.warning),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('تصفير', style: AppTypography.cairo(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      for (var d in _list) {
        d.reset();
      }
    });
    await _persistProgress();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final completedCount = _list.where((d) => d.isCompleted).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'إعادة تصفير العدادات',
            onPressed: _resetAll,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              children: [
              // Progress summary bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : Colors.white,
                  border: Border(bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.2))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'أنجزت ${ArabicUtils.toArabicDigits(completedCount)} من ${ArabicUtils.toArabicDigits(_list.length)} أذكار',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cairo(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 96,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: _list.isNotEmpty ? completedCount / _list.length : 0.0,
                          backgroundColor: isDark ? Colors.white10 : Colors.black12,
                          valueColor: const AlwaysStoppedAnimation<Color>(AppColors.success),
                          minHeight: 8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Dhikr Cards List
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    final dhikr = _list[index];
                    return _buildDhikrCard(context, dhikr, index);
                  },
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
  }

  Widget _buildDhikrCard(BuildContext context, DhikrModel dhikr, int index) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDone = dhikr.isCompleted;

    String repeatLabel;
    if (dhikr.targetCount == 1) {
      repeatLabel = 'مرة واحدة';
    } else if (dhikr.targetCount == 3) {
      repeatLabel = '٣ مرات';
    } else if (dhikr.targetCount == 4) {
      repeatLabel = '٤ مرات';
    } else if (dhikr.targetCount == 7) {
      repeatLabel = '٧ مرات';
    } else if (dhikr.targetCount == 10) {
      repeatLabel = '١٠ مرات';
    } else {
      repeatLabel = '${ArabicUtils.toArabicDigits(dhikr.targetCount)} مرة';
    }

    return Card(
      elevation: isDone ? 1 : 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isDone ? AppColors.success.withValues(alpha: 0.5) : AppColors.gold.withValues(alpha: 0.25),
          width: isDone ? 1.5 : 1.0,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: isDone ? null : () => _incrementDhikr(index),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Header: Dhikr Index, Repeat Badge & Action Buttons
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.03) : Colors.black.withValues(alpha: 0.02),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: (isDark ? AppColors.gold : AppColors.primary).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'الذكر ${ArabicUtils.toArabicDigits(index + 1)} من ${ArabicUtils.toArabicDigits(_list.length)}',
                            style: AppTypography.cairo(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.goldLight : AppColors.primary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
                          ),
                          child: Text(
                            repeatLabel,
                            style: AppTypography.cairo(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isDark ? AppColors.goldLight : AppColors.goldDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    color: AppColors.gold,
                    tooltip: 'نسخ الذكر',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: dhikr.text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'تم نسخ الذكر المبارك إلى الحافظة',
                            style: AppTypography.cairo(fontWeight: FontWeight.bold),
                          ),
                          backgroundColor: AppColors.primary,
                          duration: const Duration(seconds: 2),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                  if (dhikr.currentCount > 0) ...[
                    const SizedBox(width: 12),
                    IconButton(
                      key: ValueKey('dhikr_minus_${dhikr.id}'),
                      icon: const Icon(Icons.exposure_minus_1_rounded, size: 18),
                      color: Colors.grey,
                      tooltip: 'تراجع عن عدّة واحدة',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _decrementDhikr(dhikr),
                    ),
                  ],
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Dhikr Text
                  Text(
                    dhikr.text,
                    textAlign: TextAlign.justify,
                    textDirection: TextDirection.rtl,
                    style: AppTypography.amiri(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppColors.textDark,
                      height: 1.9,
                    ),
                  ),
                  if (dhikr.benefit.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withValues(alpha: isDark ? 0.08 : 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.stars_rounded, color: AppColors.gold, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              dhikr.benefit,
                              style: AppTypography.cairo(
                                fontSize: 12,
                                color: isDark ? AppColors.goldLight : AppColors.goldDark,
                                height: 1.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (dhikr.source.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'المصدر: ${dhikr.source}',
                      style: AppTypography.cairo(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
            ),

            // Linear mini-progress for the single dhikr
            if (dhikr.targetCount > 1)
              ClipRRect(
                child: LinearProgressIndicator(
                  value: dhikr.progress,
                  backgroundColor: isDark ? Colors.white10 : Colors.black12,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isDone ? AppColors.success : AppColors.gold,
                  ),
                  minHeight: 4,
                ),
              ),

            // Interactive Counter Button Area
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: isDone
                    ? AppColors.success.withValues(alpha: 0.15)
                    : AppColors.primary,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isDone ? Icons.check_circle_rounded : Icons.touch_app_rounded,
                    color: isDone ? AppColors.success : AppColors.goldLight,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    isDone
                        ? 'اكتمل الذكر بفضل الله'
                        : 'انقر للعد: ${ArabicUtils.toArabicDigits(dhikr.currentCount)} / ${ArabicUtils.toArabicDigits(dhikr.targetCount)}',
                    style: AppTypography.cairo(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: isDone ? AppColors.success : AppColors.goldLight,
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
