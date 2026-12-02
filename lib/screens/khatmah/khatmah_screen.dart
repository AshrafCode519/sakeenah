import 'package:flutter/material.dart';
import '../../core/services/quran_15_lines_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../models/khatmah_plan.dart';
import '../quran/surah_reader_screen.dart';

class KhatmahScreen extends StatefulWidget {
  const KhatmahScreen({super.key});

  @override
  State<KhatmahScreen> createState() => _KhatmahScreenState();
}

class _KhatmahScreenState extends State<KhatmahScreen> {
  KhatmahPlan? _plan;
  Map<String, DailyWirdHistoryEntry> _history = {};
  int _currentStreak = 0;
  int _longestStreak = 0;
  int _bookmarkPage = 1;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    setState(() {
      _plan = storage.getKhatmahPlan();
      _history = storage.getHistoryMap();
      _currentStreak = storage.getCurrentStreakDays();
      _longestStreak = storage.getLongestStreakDays();
      _bookmarkPage = storage.bookmarkPage;
      _loading = false;
    });
  }

  Future<void> _createPlan(int targetDays, String title, int startPage) async {
    final storage = await StorageService.getInstance();
    final now = DateTime.now();
    final plan = KhatmahPlan(
      isActive: true,
      title: title,
      startDate: now,
      targetDays: targetDays,
      startPage: startPage,
      currentPage: startPage,
    );
    await storage.saveKhatmahPlan(plan);
    _load();
  }

  Future<void> _openCreateDialog({KhatmahPlan? existing}) async {
    int selectedDays = existing?.targetDays ?? 30;
    int startFrom = existing?.startPage ?? 1;
    final bool isEditing = existing != null;
    final presets = [
      (days: 15, label: 'ختمة سريعة (١٥ يوماً — جزآن/يوم)'),
      (days: 30, label: 'ختمة شهرية (٣٠ يوماً — جزء/يوم)'),
      (days: 60, label: 'ختمة ميسرة (٦٠ يوماً — حزب/يوم)'),
      (days: 150, label: 'ورد ٤ صفحات يومياً (١٥٠ يوماً)'),
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            isEditing ? 'تعديل خطة الختمة' : 'إنشاء خطة ختمة ذكية',
            style: AppTypography.cairo(fontWeight: FontWeight.bold),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اختر وتيرة الختمة المناسبة:',
                  style: AppTypography.cairo(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.goldDark,
                  ),
                ),
                const SizedBox(height: 8),
                ...presets.map((p) {
                  final sel = selectedDays == p.days;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      sel
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: AppColors.primary,
                    ),
                    title: Text(p.label, style: AppTypography.cairo(fontSize: 13)),
                    onTap: () => setLocal(() => selectedDays = p.days),
                  );
                }),
                if (!isEditing) ...[
                  const Divider(),
                  Text(
                    'نقطة البدء:',
                    style: AppTypography.cairo(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.goldDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text('من أول المصحف (ص ١)',
                            style: AppTypography.cairo(fontSize: 12)),
                        selected: startFrom == 1,
                        onSelected: (_) => setLocal(() => startFrom = 1),
                      ),
                      if (_bookmarkPage > 1)
                        ChoiceChip(
                          label: Text(
                              'من الفاصلة (ص ${ArabicUtils.toArabicDigits(_bookmarkPage)})',
                              style: AppTypography.cairo(fontSize: 12)),
                          selected: startFrom == _bookmarkPage,
                          onSelected: (_) =>
                              setLocal(() => startFrom = _bookmarkPage),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء', style: AppTypography.cairo()),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                isEditing ? 'حفظ التعديل' : 'بدء الخطة',
                style: AppTypography.cairo(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      if (isEditing) {
        final storage = await StorageService.getInstance();
        await storage.saveKhatmahPlan(
          existing.copyWith(
            title: 'ختمة ${ArabicUtils.toArabicDigits(selectedDays)} يوماً',
            targetDays: selectedDays,
          ),
        );
        _load();
      } else {
        await _createPlan(
          selectedDays,
          'ختمة ${ArabicUtils.toArabicDigits(selectedDays)} يوماً',
          startFrom,
        );
      }
    }
  }

  Future<void> _confirmDeletePlan() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إنهاء خطة الختمة الحالية؟',
            style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        content: Text(
          'سيتم إزالة الخطة الحالية ويمكنك إنشاء خطة ختمة جديدة في أي وقت (سيظل سجل التزامك اليومي محفوظاً).',
          style: AppTypography.cairo(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إبقاء الخطة', style: AppTypography.cairo()),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('حذف الخطة',
                style: AppTypography.cairo(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      final storage = await StorageService.getInstance();
      await storage.clearKhatmahPlan();
      _load();
    }
  }

  Future<void> _openMushafAtPage(int page) async {
    await Quran15LinesService.instance.init();
    final surah = Quran15LinesService.instance.getSurahForPage(page);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SurahReaderScreen(surah: surah, initialPage: page),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'مُخطّط الختمة وسجل الالتزام',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.gold))
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 880),
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: [
                      _buildPlanCard(isDark),
                      const SizedBox(height: 18),
                      _buildStreaksAndHeatmapCard(isDark),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildPlanCard(bool isDark) {
    final plan = _plan;
    if (plan == null || !plan.isActive) {
      return Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: AppColors.islamicGradient,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.45)),
        ),
        child: Column(
          children: [
            const Icon(Icons.auto_stories_rounded,
                color: AppColors.goldLight, size: 44),
            const SizedBox(height: 12),
            Text(
              'ابدأ خطة ختمة ذكية للقرآن الكريم',
              style: AppTypography.cairo(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.goldLight,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'يتم تحديث وردك اليومي تلقائياً عند قراءة أي صفحة في المصحف ويعيد حساب الصفحات المتبقية لضمان الختم في موعدك.',
              textAlign: TextAlign.center,
              style: AppTypography.cairo(
                fontSize: 13,
                color: Colors.white70,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: AppColors.primaryDark,
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.add_task_rounded),
              label: Text(
                'إعداد خطة الختمة الآن',
                style: AppTypography.cairo(fontWeight: FontWeight.bold),
              ),
              onPressed: _openCreateDialog,
            ),
          ],
        ),
      );
    }

    final pct = (plan.progressRatio * 100).round();
    final dailyNeeded = plan.dailyPagesRequired();
    final delta = plan.pageDeltaFromSchedule();
    final end = plan.targetEndDate;
    final endDateStr =
        '${end.year}/${end.month.toString().padLeft(2, '0')}/${end.day.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: AppColors.islamicGradient,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  plan.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: AppColors.goldLight,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (plan.isCompleted ? AppColors.success : AppColors.gold)
                      .withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  plan.isCompleted
                      ? 'مكتملة ١٠٠%'
                      : '${ArabicUtils.toArabicDigits(pct)}%',
                  style: AppTypography.cairo(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.goldLight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: plan.progressRatio,
              minHeight: 10,
              backgroundColor: Colors.white24,
              valueColor: AlwaysStoppedAnimation<Color>(
                plan.isCompleted ? AppColors.success : AppColors.gold,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _statBox(
                'الصفحة الحالية',
                '${ArabicUtils.toArabicDigits(plan.currentPage)} / ٦٠٤',
              ),
              const SizedBox(width: 8),
              _statBox(
                plan.isCompleted ? 'المتبقي' : 'الورد اليومي',
                plan.isCompleted
                    ? '٠ صفحة'
                    : '${ArabicUtils.toArabicDigits(dailyNeeded)} ص/يوم',
              ),
              const SizedBox(width: 8),
              _statBox(
                'موعد الختم',
                endDateStr,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              plan.isCompleted
                  ? 'هنيئاً لك إتمام كتاب الله! نسأل الله لك القبول والرفعة بالقرآن.'
                  : delta >= 0
                      ? 'أداؤك منتظم ومتقدّم عن الجدول بـ ${ArabicUtils.toArabicDigits(delta)} صفحة'
                      : 'تحتاج لقراءة ${ArabicUtils.toArabicDigits(delta.abs())} صفحة لتلحق بالخطة الأصلية (${ArabicUtils.toArabicDigits(plan.remainingPages)} صفحة متبقية)',
              style: AppTypography.cairo(fontSize: 12.5, color: Colors.white),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.gold,
              foregroundColor: AppColors.primaryDark,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: Icon(plan.isCompleted
                ? Icons.add_task_rounded
                : Icons.menu_book_rounded),
            label: Text(
              plan.isCompleted
                  ? 'ابدأ ختمة جديدة'
                  : 'اقرأ وردك الآن (ص ${ArabicUtils.toArabicDigits(plan.currentPage)})',
              style: AppTypography.cairo(fontWeight: FontWeight.bold),
            ),
            onPressed: plan.isCompleted
                ? () => _openCreateDialog()
                : () => _openMushafAtPage(plan.currentPage),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  onPressed: () => _openCreateDialog(existing: plan),
                  label: Text('تعديل الوتيرة',
                      style: AppTypography.cairo(fontSize: 12.5)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent.shade100,
                  side: BorderSide(
                      color: Colors.redAccent.withValues(alpha: 0.4)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                onPressed: _confirmDeletePlan,
                label: Text('حذف', style: AppTypography.cairo(fontSize: 12.5)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statBox(String label, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
        ),
        child: Column(
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.cairo(fontSize: 10.5, color: Colors.white70),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                val,
                style: AppTypography.cairo(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldLight,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStreaksAndHeatmapCard(bool isDark) {
    final now = DateTime.now();
    final todayUtc = DateTime.utc(now.year, now.month, now.day);
    final days = List.generate(28, (i) {
      final d = todayUtc.subtract(Duration(days: 27 - i));
      final iso =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      return (date: d, entry: _history[iso]);
    });

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkCard : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'سلاسل الالتزام وآخر ٢٨ يوماً',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primary,
                  ),
                ),
              ),
              const Icon(Icons.local_fire_department_rounded,
                  color: AppColors.gold),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _streakMetricCard(
                  isDark,
                  'السلسلة الحالية',
                  '${ArabicUtils.toArabicDigits(_currentStreak)} يوم',
                  Icons.bolt_rounded,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _streakMetricCard(
                  isDark,
                  'أطول سلسلة التزام',
                  '${ArabicUtils.toArabicDigits(_longestStreak)} يوم',
                  Icons.emoji_events_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: days.length,
            itemBuilder: (context, idx) {
              final item = days[idx];
              final score = item.entry?.scorePercent ?? 0;
              Color tileColor;
              if (score == 0) {
                tileColor = isDark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.05);
              } else if (score < 50) {
                tileColor = AppColors.primary.withValues(alpha: 0.35);
              } else if (score < 85) {
                tileColor = AppColors.primary.withValues(alpha: 0.65);
              } else {
                tileColor = AppColors.success;
              }
              return Tooltip(
                message:
                    '${item.date.day}/${item.date.month}: ${ArabicUtils.toArabicDigits(score)}%',
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tileColor,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: score > 0
                          ? AppColors.gold.withValues(alpha: 0.35)
                          : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    ArabicUtils.toArabicDigits(item.date.day),
                    style: AppTypography.cairo(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: score >= 50
                          ? Colors.white
                          : (isDark ? Colors.white60 : AppColors.textMuted),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _streakMetricCard(
    bool isDark,
    String title,
    String value,
    IconData icon,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.parchment,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.gold, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
