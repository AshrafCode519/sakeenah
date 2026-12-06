import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/prayer_times_service.dart';
import '../../core/services/ramadan_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/locations_data.dart';
import '../../models/location_model.dart';

/// The Ramadan timetable (imsak, Fajr, iftar) for the user's city, with the
/// suhoor reminder, a Ramadan khatmah, and a fasting / taraweeh tracker.
class ImsakiyaScreen extends StatefulWidget {
  /// City wall-clock time to treat as now (tests).
  final DateTime? nowOverride;

  const ImsakiyaScreen({super.key, this.nowOverride});

  @override
  State<ImsakiyaScreen> createState() => _ImsakiyaScreenState();
}

class _ImsakiyaScreenState extends State<ImsakiyaScreen> {
  static const _weekdays = [
    'الإثنين',
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];
  static const _months = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  bool _loading = true;
  LocationModel _location = LocationsData.allLocations.first;
  RamadanCalendar? _calendar;
  List<PrayerTimeItem> _today = const [];
  List<PrayerTimeItem> _tomorrow = const [];
  int _offset = 0;
  Set<int> _fasted = {};
  Set<int> _taraweeh = {};
  bool _suhoorOn = false;
  int _suhoorMinutes = 45;
  Timer? _ticker;

  DateTime get _cityNow =>
      widget.nowOverride ?? PrayerTimesService.nowInLocation(_location);

  DateTime get _cityToday {
    final n = _cityNow;
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    _load();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final storage = await StorageService.getInstance();
    final base = storage.getCustomLocation() ??
        LocationsData.getLocation(
          storage.selectedCountry,
          storage.selectedCity,
          storage.selectedGovernorate,
        );
    final loc = PrayerTimesService.applyMethodOverride(
      base,
      storage.prayerCalculationMethodOverride,
    );
    _location = loc;
    final offset = storage.hijriOffsetDays;
    final today = _cityToday;

    // Today and tomorrow first: loading them also brings the API's Hijri
    // dates for this month, which decide which Ramadan to show.
    final near = await PrayerTimesService.getPrayerTimesForDays(
      loc,
      firstCityDate: today,
      dayCount: 2,
    );
    final year = RamadanService.targetHijriYear(today, offsetDays: offset);
    final calendar = await RamadanService.loadCalendar(
      loc,
      hijriYear: year,
      cityToday: today,
      offsetDays: offset,
    );
    if (!mounted) return;
    setState(() {
      _offset = offset;
      _calendar = calendar;
      _today = near.isNotEmpty ? near.first.items : const [];
      _tomorrow = near.length > 1 ? near[1].items : const [];
      _fasted = storage.ramadanMarkedDays(year, StorageService.ramadanFastedKind);
      _taraweeh =
          storage.ramadanMarkedDays(year, StorageService.ramadanTaraweehKind);
      _suhoorOn = storage.ramadanSuhoorReminderEnabled;
      _suhoorMinutes = storage.ramadanSuhoorReminderMinutes;
      _loading = false;
    });
  }

  Future<void> _setOffset(int value) async {
    if (value == _offset) return;
    final storage = await StorageService.getInstance();
    await storage.setHijriOffsetDays(value);
    setState(() => _loading = true);
    await _load();
    unawaited(SystemNotificationService.instance.scheduleUpcomingPrayerAlarms());
  }

  Future<void> _toggleMark(String kind, int day) async {
    final calendar = _calendar;
    if (calendar == null) return;
    final storage = await StorageService.getInstance();
    final set = kind == StorageService.ramadanFastedKind ? _fasted : _taraweeh;
    final marked = !set.contains(day);
    await storage.setRamadanDayMarked(
      calendar.hijriYear,
      kind,
      day,
      marked: marked,
    );
    if (!mounted) return;
    setState(() => marked ? set.add(day) : set.remove(day));
  }

  Future<void> _setSuhoorReminder(bool on) async {
    final storage = await StorageService.getInstance();
    await storage.setRamadanSuhoorReminderEnabled(on);
    if (on) {
      await SystemNotificationService.instance.requestPermissions();
    }
    if (!mounted) return;
    setState(() => _suhoorOn = on);
    if (on && !storage.systemNotificationsEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'إشعارات النظام متوقفة في الإعدادات، فلن يصل تذكير السحور حتى تفعّلها.',
            style: AppTypography.cairo(),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    unawaited(SystemNotificationService.instance.scheduleUpcomingPrayerAlarms());
  }

  Future<void> _setSuhoorMinutes(int minutes) async {
    final storage = await StorageService.getInstance();
    await storage.setRamadanSuhoorReminderMinutes(minutes);
    if (!mounted) return;
    setState(() => _suhoorMinutes = minutes);
    unawaited(SystemNotificationService.instance.scheduleUpcomingPrayerAlarms());
  }

  Future<void> _startKhatmah() async {
    final calendar = _calendar;
    if (calendar == null || calendar.isEmpty) return;
    final storage = await StorageService.getInstance();
    final existing = storage.getKhatmahPlan();
    if (existing != null && existing.isActive && !existing.isCompleted) {
      if (!mounted) return;
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            'استبدال الختمة الحالية؟',
            style: AppTypography.cairo(fontWeight: FontWeight.bold),
          ),
          content: Text(
            'لديك «${existing.title}» جارية. ستبدأ ختمة رمضان من أول المصحف بدلاً منها.',
            style: AppTypography.cairo(fontSize: 13.5, height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء', style: AppTypography.cairo()),
            ),
            ElevatedButton(
              key: const ValueKey('confirm_ramadan_khatmah'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(
                'ابدأ ختمة رمضان',
                style: AppTypography.cairo(color: Colors.white),
              ),
            ),
          ],
        ),
      );
      if (replace != true) return;
    }
    final plan = RamadanService.khatmahPlanFor(calendar, cityToday: _cityToday);
    await storage.saveKhatmahPlan(plan);
    if (!mounted) return;
    final perDay = (604 / plan.targetDays).ceil();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'بدأت ${plan.title}: نحو ${ArabicUtils.toArabicDigits(perDay)} صفحة يومياً لتختم في ${RamadanService.daysPhrase(plan.targetDays)}.',
          style: AppTypography.cairo(),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _clock(DateTime t) {
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    return ArabicUtils.toArabicDigits('$h:$m');
  }

  String _dateLabel(DateTime d) =>
      '${_weekdays[d.weekday - 1]} ${ArabicUtils.toArabicDigits(d.day)} ${_months[d.month - 1]}';

  @override
  Widget build(BuildContext context) {
    final calendar = _calendar;
    final title = calendar == null
        ? 'إمساكية رمضان'
        : 'إمساكية رمضان ${ArabicUtils.toArabicDigits(calendar.hijriYear)} هـ';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title,
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      body: _loading || calendar == null
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.gold),
            )
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      _summaryCard(context, calendar),
                      const SizedBox(height: 12),
                      _startCard(context, calendar),
                      const SizedBox(height: 12),
                      _actionsCard(context),
                      const SizedBox(height: 16),
                      _tableHeader(context),
                      for (final day in calendar.days) _dayRow(context, day),
                      const SizedBox(height: 12),
                      _notes(context, calendar),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _summaryCard(BuildContext context, RamadanCalendar calendar) {
    final status = _today.isEmpty
        ? null
        : RamadanService.statusAt(
            _cityNow,
            today: _today,
            tomorrow: _tomorrow,
            offsetDays: _offset,
          );
    final target = status?.target;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [AppColors.primary, AppColors.primaryDark],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _location.shortDisplayName,
            style: AppTypography.cairo(fontSize: 12.5, color: Colors.white70),
          ),
          if (status != null) ...[
            const SizedBox(height: 4),
            Text(
              status.title,
              style: AppTypography.cairo(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            if (target != null && status.targetLabel != null)
              Text(
                '${status.targetLabel} ${RamadanService.formatCountdown(target.difference(_cityNow))}',
                key: const ValueKey('imsakiya_countdown'),
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldLight,
                ),
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _stat(
                Icons.check_circle_rounded,
                'الصيام: ${ArabicUtils.toArabicDigits(_fasted.length)} من ${ArabicUtils.toArabicDigits(calendar.days.length)}',
                const ValueKey('fasted_count'),
              ),
              _stat(
                Icons.nightlight_round,
                'التراويح: ${ArabicUtils.toArabicDigits(_taraweeh.length)}',
                const ValueKey('taraweeh_count'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(IconData icon, String text, Key key) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.gold),
        const SizedBox(width: 4),
        Text(
          text,
          key: key,
          style: AppTypography.cairo(fontSize: 13, color: Colors.white),
        ),
      ],
    );
  }

  /// A Material surface, so the switch and buttons inside show their ink.
  Widget _card(BuildContext context, {required Widget child}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: isDark ? AppColors.darkCard : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.gold.withValues(alpha: 0.3)),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }

  Widget _startCard(BuildContext context, RamadanCalendar calendar) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final first = calendar.firstDate;
    final muted = isDark ? Colors.white70 : AppColors.textMuted;
    // A positive offset makes every Hijri date later, so Ramadan starts a
    // Gregorian day earlier.
    final options = <(int, String)>[
      (1, 'يبدأ أبكر بيوم'),
      (0, 'حسب التقويم'),
      (-1, 'يتأخر يوماً'),
    ];
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            first == null
                ? 'بداية رمضان'
                : 'أول أيام رمضان: ${_dateLabel(first)}',
            key: const ValueKey('ramadan_first_day'),
            style: AppTypography.cairo(
              fontSize: 14.5,
              fontWeight: FontWeight.bold,
              color: isDark ? AppColors.goldLight : AppColors.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'يُحسب من تقويم أم القرى. إن أُعلنت الرؤية في بلدك بخلافه فعدّل البداية:',
            style: AppTypography.cairo(fontSize: 12.5, color: muted, height: 1.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (value, label) in options)
                ChoiceChip(
                  key: ValueKey('ramadan_offset_$value'),
                  label: Text(label, style: AppTypography.cairo(fontSize: 12.5)),
                  selected: _offset == value,
                  onSelected: (_) => _setOffset(value),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionsCard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.white70 : AppColors.textMuted;
    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const ValueKey('suhoor_reminder_switch'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppColors.gold,
            value: _suhoorOn,
            onChanged: _setSuhoorReminder,
            title: Text(
              'تذكير السحور',
              style: AppTypography.cairo(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'قبل أذان الفجر بـ ${ArabicUtils.toArabicDigits(_suhoorMinutes)} دقيقة في أيام رمضان',
              style: AppTypography.cairo(fontSize: 12, color: muted),
            ),
          ),
          if (_suhoorOn)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final m in StorageService.suhoorReminderMinuteOptions)
                  ChoiceChip(
                    key: ValueKey('suhoor_minutes_$m'),
                    label: Text(
                      '${ArabicUtils.toArabicDigits(m)} د',
                      style: AppTypography.cairo(fontSize: 12.5),
                    ),
                    selected: _suhoorMinutes == m,
                    onSelected: (_) => _setSuhoorMinutes(m),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey('start_ramadan_khatmah'),
            onPressed: _startKhatmah,
            style: OutlinedButton.styleFrom(
              foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
              side: BorderSide(color: AppColors.gold.withValues(alpha: 0.6)),
              padding: const EdgeInsets.symmetric(vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.menu_book_rounded),
            label: Text(
              'ابدأ ختمة رمضان',
              style: AppTypography.cairo(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tableHeader(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = AppTypography.cairo(
      fontSize: 12,
      fontWeight: FontWeight.bold,
      color: isDark ? AppColors.goldLight : AppColors.primary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          SizedBox(width: 84, child: Text('اليوم', style: style)),
          Expanded(child: Text('الإمساك', style: style, textAlign: TextAlign.center)),
          Expanded(child: Text('الفجر', style: style, textAlign: TextAlign.center)),
          Expanded(child: Text('المغرب', style: style, textAlign: TextAlign.center)),
          const SizedBox(
            width: 34,
            child: Tooltip(
              message: 'صمت',
              child: Icon(Icons.check_circle_outline, size: 18, color: AppColors.gold),
            ),
          ),
          const SizedBox(
            width: 34,
            child: Tooltip(
              message: 'صلّيت التراويح',
              child: Icon(Icons.nightlight_outlined, size: 18, color: AppColors.gold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dayRow(BuildContext context, RamadanDay day) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final today = _cityToday;
    final isToday = day.date == today;
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    // A day can be marked fasted once it has begun; its taraweeh is prayed
    // the night before, so that one opens a day earlier.
    final canFast = !day.date.isAfter(today);
    final canTaraweeh = !day.date.isAfter(tomorrow);
    final textColor = isDark ? Colors.white : AppColors.textDark;
    final timeStyle = AppTypography.cairo(fontSize: 13.5, color: textColor);

    return Container(
      key: ValueKey('imsakiya_day_${day.day}'),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: isToday
            ? AppColors.gold.withValues(alpha: isDark ? 0.22 : 0.16)
            : (isDark ? AppColors.darkCard : Colors.white),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isToday
              ? AppColors.gold
              : AppColors.gold.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${ArabicUtils.toArabicDigits(day.day)} رمضان',
                  style: AppTypography.cairo(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primary,
                  ),
                ),
                Text(
                  _dateLabel(day.date),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
                    fontSize: 10.5,
                    color: isDark ? Colors.white60 : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Text(_clock(day.imsak), style: timeStyle, textAlign: TextAlign.center),
          ),
          Expanded(
            child: Text(_clock(day.fajr), style: timeStyle, textAlign: TextAlign.center),
          ),
          Expanded(
            child: Text(
              _clock(day.maghrib),
              style: timeStyle.copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
          _markButton(
            key: ValueKey('fast_day_${day.day}'),
            marked: _fasted.contains(day.day),
            enabled: canFast,
            icon: Icons.check_circle_rounded,
            emptyIcon: Icons.radio_button_unchecked_rounded,
            tooltip: 'صمت اليوم ${ArabicUtils.toArabicDigits(day.day)}',
            onTap: () => _toggleMark(StorageService.ramadanFastedKind, day.day),
          ),
          _markButton(
            key: ValueKey('taraweeh_day_${day.day}'),
            marked: _taraweeh.contains(day.day),
            enabled: canTaraweeh,
            icon: Icons.nightlight_round,
            emptyIcon: Icons.nightlight_outlined,
            tooltip: 'تراويح ليلة ${ArabicUtils.toArabicDigits(day.day)}',
            onTap: () => _toggleMark(StorageService.ramadanTaraweehKind, day.day),
          ),
        ],
      ),
    );
  }

  Widget _markButton({
    required Key key,
    required bool marked,
    required bool enabled,
    required IconData icon,
    required IconData emptyIcon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: 34,
      height: 34,
      child: IconButton(
        key: key,
        padding: EdgeInsets.zero,
        iconSize: 20,
        tooltip: tooltip,
        onPressed: enabled ? onTap : null,
        icon: Icon(
          marked ? icon : emptyIcon,
          color: marked
              ? AppColors.gold
              : (enabled ? AppColors.textMuted : AppColors.textMuted.withValues(alpha: 0.35)),
        ),
      ),
    );
  }

  Widget _notes(BuildContext context, RamadanCalendar calendar) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final style = AppTypography.cairo(
      fontSize: 12,
      color: isDark ? Colors.white60 : AppColors.textMuted,
      height: 1.6,
    );
    final anyOffline = calendar.days.any((d) => !d.fromApi);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'الإمساك قبل الفجر بعشر دقائق احتياطاً، ويحرم الطعام والشراب بدخول وقت الفجر. الإمساك والفجر صباحاً والمغرب مساءً.',
          style: style,
        ),
        if (anyOffline)
          Text(
            'بعض المواعيد محسوبة دون اتصال بالإنترنت وقد تختلف دقائق عن التقويم الرسمي.',
            key: const ValueKey('imsakiya_offline_note'),
            style: style,
          ),
      ],
    );
  }
}
