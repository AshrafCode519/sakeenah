import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/backup_file_service.dart';
import '../../core/services/card_exporter.dart';
import '../../core/services/desktop_window_service.dart';
import '../../core/services/platform_notifier.dart';
import '../../core/services/prayer_times_service.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/services/update_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/locations_data.dart';
import '../../models/app_update_info.dart';
import '../../models/location_model.dart';
import '../khatmah/khatmah_screen.dart';
import '../prayers/widgets/country_city_picker_dialog.dart';
import '../ramadan/imsakiya_screen.dart';
import '../widgets/alert_health_banner.dart';
import '../widgets/update_dialog.dart';
import 'adhan_settings_screen.dart';
import 'audio_downloads_screen.dart';

class SettingsScreen extends StatefulWidget {
  final Function(bool isDark)? onThemeChanged;

  const SettingsScreen({super.key, this.onThemeChanged});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isDark = false;
  bool _floatingAthkar = true;
  int _floatingInterval = 15;
  bool _athkarNotifications = false;
  int _athkarNotificationInterval = 60;
  bool _systemNotificationsEnabled = true;
  bool _prayerNotificationsEnabled = true;
  bool _qiyamReminderEnabled = false;
  bool _fastingReminderEnabled = false;
  bool _ramadanMode = true;
  bool _hanafiAsr = false;
  int _hijriOffsetDays = 0;
  bool _minimizeToTray = true;
  bool _doublePageDesktop = true;
  bool _tajweedColorsEnabled = false;
  bool _syncPageWithSurahAudio = true;
  int _calculationMethodOverride = 0;
  String _selectedReciter = QuranAudioService.defaultReciterId;
  LocationModel _currentLocation = LocationsData.allLocations.first;
  bool _autoCheckUpdates = true;
  bool _isCheckingUpdate = false;
  int _lastUpdateCheckMs = 0;
  AppUpdateInfo? _cachedAvailableUpdate;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final storage = await StorageService.getInstance();
    final baseLoc = storage.getCustomLocation() ??
        LocationsData.getLocation(
          storage.selectedCountry,
          storage.selectedCity,
          storage.selectedGovernorate,
        );
    final methodOverride = storage.prayerCalculationMethodOverride;
    final resolvedLoc =
        PrayerTimesService.applyMethodOverride(baseLoc, methodOverride);

    AppUpdateInfo? cachedUpdate;
    final cachedRaw = storage.cachedLatestReleaseJson;
    if (cachedRaw != null) {
      try {
        final info = UpdateService.parseReleaseJson(
          jsonDecode(cachedRaw) as Map<String, dynamic>,
        );
        if (info != null && UpdateService.isNewerVersion(info.version)) {
          cachedUpdate = info;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _isDark = storage.isDarkMode;
      _floatingAthkar = storage.floatingAthkarEnabled;
      _floatingInterval = storage.floatingIntervalMinutes;
      _athkarNotifications = storage.athkarNotificationsEnabled;
      _athkarNotificationInterval = storage.athkarNotificationIntervalMinutes;
      _systemNotificationsEnabled = storage.systemNotificationsEnabled;
      _prayerNotificationsEnabled = storage.prayerNotificationsEnabled;
      _qiyamReminderEnabled = storage.qiyamReminderEnabled;
      _fastingReminderEnabled = storage.fastingReminderEnabled;
      _ramadanMode = storage.ramadanModeEnabled;
      _hanafiAsr = storage.useHanafiAsr;
      _hijriOffsetDays = storage.hijriOffsetDays;
      _minimizeToTray = storage.minimizeToTrayOnClose;
      _doublePageDesktop = storage.doublePageDesktopMushaf;
      _tajweedColorsEnabled = storage.tajweedColorsEnabled;
      _syncPageWithSurahAudio = storage.syncMushafPageWithSurahAudio;
      _calculationMethodOverride = methodOverride;
      _selectedReciter = QuranAudioService().selectedReciter;
      _currentLocation = resolvedLoc;
      _autoCheckUpdates = storage.autoCheckUpdates;
      _lastUpdateCheckMs = storage.lastUpdateCheckMs;
      _cachedAvailableUpdate = cachedUpdate;
    });
  }

  Future<void> _checkForUpdatesManually() async {
    if (_isCheckingUpdate) return;
    setState(() => _isCheckingUpdate = true);

    final result = await UpdateService.checkForUpdates(force: true);
    final storage = await StorageService.getInstance();
    if (!mounted) return;

    setState(() {
      _isCheckingUpdate = false;
      _lastUpdateCheckMs = storage.lastUpdateCheckMs;
      if (result.hasUpdate) {
        _cachedAvailableUpdate = result.updateInfo;
      } else if (result.status == UpdateCheckStatus.upToDate) {
        _cachedAvailableUpdate = null;
      }
    });

    if (result.hasUpdate && result.updateInfo != null) {
      DesktopWindowService.availableUpdate.value = result.updateInfo;
      await UpdateDialog.show(
        context,
        result.updateInfo!,
        onSkipped: () {
          DesktopWindowService.availableUpdate.value = null;
          if (mounted) {
            setState(() => _cachedAvailableUpdate = null);
          }
        },
      );
      return;
    }
    DesktopWindowService.availableUpdate.value = null;

    final message = result.status == UpdateCheckStatus.upToDate
        ? 'أنت تستخدم أحدث إصدار من سَكِينة (${ArabicUtils.toArabicDigits(UpdateService.currentVersion)})'
        : 'تعذّر التحقق من التحديثات، تحقق من اتصالك بالإنترنت';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.cairo()),
        backgroundColor: result.status == UpdateCheckStatus.upToDate
            ? AppColors.success
            : AppColors.warning,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _exportBackup() async {
    final storage = await StorageService.getInstance();
    final jsonStr = storage.exportBackupJson();
    final saved = await BackupFileService.saveBackup(jsonStr);
    if (saved.status == BackupSaveStatus.cancelled) return;
    final failed = saved.status == BackupSaveStatus.failed;
    // Without a file the backup would be lost, so keep it on the clipboard.
    if (failed) await Clipboard.setData(ClipboardData(text: jsonStr));
    if (!mounted) return;

    final location = saved.location ?? '';
    final String message;
    if (failed) {
      message = 'تعذّر حفظ الملف، فنُسخت النسخة الاحتياطية إلى الحافظة. '
          'الصقها في ملاحظة أو رسالة لتحتفظ بها.';
    } else if (saved.isLocalPath) {
      message = 'تم حفظ النسخة الاحتياطية في:\n$location';
    } else {
      message = 'تم حفظ النسخة الاحتياطية${location.isEmpty ? '' : ' «$location»'}. '
          'لاستعادتها اختر «استعادة نسخة احتياطية» ثم «اختيار ملف».';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppTypography.cairo(fontSize: 12.5)),
        backgroundColor: failed ? AppColors.warning : AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        action: saved.isLocalPath && location.isNotEmpty
            ? SnackBarAction(
                label: 'فتح المجلد',
                textColor: Colors.white,
                onPressed: () => UpdateService.openContainingFolder(location),
              )
            : null,
      ),
    );
  }

  Future<void> _importBackup() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _ImportBackupDialog(),
    );

    if (raw == null || raw.trim().isEmpty) return;
    final storage = await StorageService.getInstance();
    final ok = await storage.importBackupJson(raw.trim());
    if (ok) {
      // The backup may bring another city, method or reminder settings.
      unawaited(SystemNotificationService.instance.scheduleUpcomingPrayerAlarms());
      unawaited(SystemNotificationService.instance.syncDesktopTrayBehavior());
      unawaited(SystemNotificationService.instance.syncNextPrayerTrayStatus());
    }
    if (!mounted) return;
    if (ok) {
      widget.onThemeChanged?.call(storage.isDarkMode);
      await _loadSettings();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'تمت استعادة الفواصل وخطة الختمة والإعدادات بنجاح'
              : 'تعذّرت الاستعادة: هذا الملف أو النص ليس نسخة احتياطية صالحة من سَكِينة',
          style: AppTypography.cairo(),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _athkarIntervalLabel(int minutes) {
    if (minutes < 60) return '${ArabicUtils.toArabicDigits(minutes)} دقيقة';
    final hours = minutes ~/ 60;
    switch (hours) {
      case 1:
        return 'ساعة';
      case 2:
        return 'ساعتين';
      default:
        return '${ArabicUtils.toArabicDigits(hours)} ساعات';
    }
  }

  String _closeToBackgroundHint() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return 'عند إغلاق النافذة يبقى سَكِينة بجوار الساعة لتصلك تنبيهات الأذان والأذكار.';
      case TargetPlatform.macOS:
        return 'عند إغلاق النافذة يبقى سَكِينة يعمل لتصلك التنبيهات؛ أعد فتحه من الـDock، وللإنهاء اضغط Cmd+Q.';
      default:
        return 'عند إغلاق النافذة يبقى سَكِينة يعمل في الخلفية لتصلك التنبيهات؛ أعد فتحه من قائمة التطبيقات.';
    }
  }

  Future<void> _confirmQuit() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إنهاء سَكِينة؟', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
        content: Text(
          'لن تصلك تنبيهات الأذان والأذكار على هذا الكمبيوتر حتى تفتح البرنامج مرة أخرى.',
          style: AppTypography.cairo(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('إلغاء', style: AppTypography.cairo()),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('إنهاء', style: AppTypography.cairo(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true) await PlatformNotifier.exitApp();
  }

  String _formatLastCheckSubtitle() {
    if (_cachedAvailableUpdate != null) {
      return 'متاح تحديث جديد: ${ArabicUtils.toArabicDigits(_cachedAvailableUpdate!.version)}';
    }
    if (_lastUpdateCheckMs <= 0) {
      return 'الإصدار الحالي: ${ArabicUtils.toArabicDigits(UpdateService.currentVersion)} • اضغط للفحص';
    }
    final dt = DateTime.fromMillisecondsSinceEpoch(_lastUpdateCheckMs);
    final formatted =
        '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return 'الإصدار ${ArabicUtils.toArabicDigits(UpdateService.currentVersion)} • آخر فحص: $formatted';
  }

  void _openLocationPicker() {
    showDialog(
      context: context,
      builder: (ctx) => CountryCityPickerDialog(
        currentLocation: _currentLocation,
        onLocationSelected: (_) => _loadSettings(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'الإعدادات والخيارات',
          style: AppTypography.cairo(fontWeight: FontWeight.bold),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text(
                'المظهر وتجربة سطح المكتب',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_rounded, color: AppColors.primary),
                      title: Text('الوضع الليلي الحقيقي', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('ألوان هادئة للعين أثناء القراءة ليلاً', style: AppTypography.cairo(fontSize: 12)),
                      value: _isDark,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _isDark = val);
                        final storage = await StorageService.getInstance();
                        await storage.setDarkMode(val);
                        widget.onThemeChanged?.call(val);
                      },
                    ),
                    // Two facing pages need a window at least 940 px wide
                    // (see SurahReaderScreen): computers, and tablets in
                    // landscape. Phones never get there, so it is hidden.
                    if (MediaQuery.sizeOf(context).longestSide >= 940) ...[
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.chrome_reader_mode_rounded, color: AppColors.primary),
                      title: Text('مصحف بصفحتين متقابلتين', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('صفحتان مثل المصحف الورقي حين تكون الشاشة عريضة', style: AppTypography.cairo(fontSize: 12)),
                      value: _doublePageDesktop,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _doublePageDesktop = val);
                        final storage = await StorageService.getInstance();
                        await storage.setDoublePageDesktopMushaf(val);
                      },
                    ),
                    ],
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.palette_rounded, color: AppColors.primary),
                      title: Text('ألوان التجويد في المصحف الشريف', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تلوين القلقلة والمدود والغنة والإقلاب تلقائياً', style: AppTypography.cairo(fontSize: 12)),
                      value: _tajweedColorsEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _tajweedColorsEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setTajweedColorsEnabled(val);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.auto_stories_outlined, color: AppColors.primary),
                      title: Text('مزامنة تقليب المصحف مع التلاوة الكاملة', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('انتقال تقريبي بين صفحات السورة أثناء استماع المجوّد (حسب طول الآيات، وقد يسبق التلاوة أو يتأخر قليلاً)', style: AppTypography.cairo(fontSize: 12)),
                      value: _syncPageWithSurahAudio,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _syncPageWithSurahAudio = val);
                        final storage = await StorageService.getInstance();
                        await storage.setSyncMushafPageWithSurahAudio(val);
                      },
                    ),
                    if (PlatformNotifier.supportsCloseToBackground) ...[
                      const Divider(height: 1),
                      SwitchListTile(
                        secondary: const Icon(Icons.dock_rounded, color: AppColors.primary),
                        title: Text(
                          defaultTargetPlatform == TargetPlatform.windows
                              ? 'التصغير لشريط النظام (Tray) عند الإغلاق'
                              : 'البقاء في الخلفية عند إغلاق النافذة',
                          style: AppTypography.cairo(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          _minimizeToTray
                              ? _closeToBackgroundHint()
                              : 'تنبيه: تنبيهات الأذان والأذكار على الكمبيوتر تصل فقط والبرنامج مفتوح.',
                          style: AppTypography.cairo(
                            fontSize: 12,
                            color: _minimizeToTray ? null : AppColors.warning,
                          ),
                        ),
                        value: _minimizeToTray,
                        activeThumbColor: AppColors.primary,
                        onChanged: (val) async {
                          setState(() => _minimizeToTray = val);
                          final storage = await StorageService.getInstance();
                          await storage.setMinimizeToTrayOnClose(val);
                          await SystemNotificationService.instance.syncDesktopTrayBehavior();
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.power_settings_new_rounded, color: AppColors.error),
                        title: Text('إنهاء سَكِينة بالكامل', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                        subtitle: Text('إيقاف البرنامج وتنبيهاته حتى تفتحه مرة أخرى', style: AppTypography.cairo(fontSize: 12)),
                        onTap: _confirmQuit,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'مواقيت الصلاة والدولة',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.location_on_rounded, color: AppColors.primary),
                      title: Text(
                        _currentLocation.displayName,
                        style: AppTypography.cairo(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        'طريقة الحساب: ${_currentLocation.methodName}',
                        style: AppTypography.cairo(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: _openLocationPicker,
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: DropdownButtonFormField<int>(
                        isExpanded: true,
                        initialValue: _calculationMethodOverride,
                        decoration: InputDecoration(
                          labelText: 'تخصيص طريقة الحساب الفقهية:',
                          labelStyle: AppTypography.cairo(fontWeight: FontWeight.bold),
                          filled: true,
                          fillColor: isDark ? AppColors.darkSurface : AppColors.parchment,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        items: PrayerTimesService.availableCalculationMethods
                            .map((m) => DropdownMenuItem(
                                  value: m.methodId,
                                  child: Text(
                                    m.nameArabic,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.cairo(fontSize: 13),
                                  ),
                                ))
                            .toList(),
                        onChanged: (val) async {
                          if (val == null) return;
                          final storage = await StorageService.getInstance();
                          await storage.setPrayerCalculationMethodOverride(val);
                          await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                          await _loadSettings();
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.balance_rounded, color: AppColors.primary),
                      title: Text('المذهب الحنفي لوقت العصر', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تأخير صلاة العصر إلى مثلي الظل', style: AppTypography.cairo(fontSize: 12)),
                      value: _hanafiAsr,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _hanafiAsr = val);
                        final storage = await StorageService.getInstance();
                        await storage.setUseHanafiAsr(val);
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.calendar_today_rounded, color: AppColors.primary),
                      title: Text('تعديل التاريخ الهجري', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تعويض فرق رؤية الهلال (± يومين)', style: AppTypography.cairo(fontSize: 12)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.remove_circle_outline_rounded),
                            onPressed: _hijriOffsetDays > -2
                                ? () async {
                                    final next = _hijriOffsetDays - 1;
                                    setState(() => _hijriOffsetDays = next);
                                    final storage = await StorageService.getInstance();
                                    await storage.setHijriOffsetDays(next);
                                  }
                                : null,
                          ),
                          Text(
                            _hijriOffsetDays == 0
                                ? '٠'
                                : '${_hijriOffsetDays > 0 ? '+' : ''}${ArabicUtils.toArabicDigits(_hijriOffsetDays)}',
                            style: AppTypography.cairo(fontWeight: FontWeight.bold),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.add_circle_outline_rounded),
                            onPressed: _hijriOffsetDays < 2
                                ? () async {
                                    final next = _hijriOffsetDays + 1;
                                    setState(() => _hijriOffsetDays = next);
                                    final storage = await StorageService.getInstance();
                                    await storage.setHijriOffsetDays(next);
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'القارئ والتلاوات',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.record_voice_over_rounded, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Text('اختيار القارئ الافتراضي:', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _selectedReciter,
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: isDark ? AppColors.darkSurface : AppColors.parchment,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        items: QuranAudioService.availableReciters.entries.map((e) {
                          return DropdownMenuItem(
                            value: e.key,
                            child: Text(
                              e.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.cairo(fontSize: 13.5),
                            ),
                          );
                        }).toList(),
                        onChanged: (val) async {
                          if (val != null) {
                            setState(() => _selectedReciter = val);
                            await QuranAudioService().setReciter(val);
                          }
                        },
                      ),
                      if (QuranAudioService.reciterQualityNotes[_selectedReciter] case final note?) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textMuted),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                note,
                                style: AppTypography.cairo(fontSize: 11.5, color: AppColors.textMuted),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const Divider(height: 24),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.download_for_offline_rounded,
                            color: AppColors.primary),
                        title: Text('مكتبة تنزيل التلاوات أوفلاين',
                            style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          'تنزيل السور أو الأجزاء بصوت القارئ النشط وإدارة المساحة',
                          style: AppTypography.cairo(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AudioDownloadsScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'نظام الإشعارات والتنبيهات (${SystemNotificationService.platformDisplayName})',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              const AlertHealthBanner(showBatteryTip: true),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.desktop_windows_rounded, color: AppColors.primary),
                      title: Text('إشعارات النظام الأصلية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('إرسال تنبيهات الأذكار والصلوات إلى شريط النظام', style: AppTypography.cairo(fontSize: 12)),
                      value: _systemNotificationsEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _systemNotificationsEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setSystemNotificationsEnabled(val);
                        if (val) {
                          await SystemNotificationService.instance.requestPermissions();
                        }
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.mosque_rounded, color: AppColors.primary),
                      title: Text('تنبيهات دخول وقت الصلاة', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('إشعار فوري وجدولة تنبيهات الصلوات الخمس', style: AppTypography.cairo(fontSize: 12)),
                      value: _prayerNotificationsEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _prayerNotificationsEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setPrayerNotificationsEnabled(val);
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey('open_adhan_settings'),
                      leading: const Icon(Icons.volume_up_rounded, color: AppColors.primary),
                      title: Text('صوت الأذان والتنبيهات', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        'المؤذن، وأذان أو اهتزاز أو صمت لكل صلاة، وتذكير قبل الأذان',
                        style: AppTypography.cairo(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.chevron_left_rounded),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdhanSettingsScreen()),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.nights_stay_rounded, color: AppColors.primary),
                      title: Text('تذكير قيام الليل (الثلث الأخير)', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تنبيه هادئ عند دخول وقت السَّحَر والمناجاة', style: AppTypography.cairo(fontSize: 12)),
                      value: _qiyamReminderEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _qiyamReminderEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setQiyamReminderEnabled(val);
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.wb_twilight_rounded, color: AppColors.primary),
                      title: Text('تذكير صيام الإثنين والخميس', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تذكير مسائي قبل يومي صيام النافلة الأسبوعيين', style: AppTypography.cairo(fontSize: 12)),
                      value: _fastingReminderEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _fastingReminderEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setFastingReminderEnabled(val);
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const ValueKey('ramadan_mode_switch'),
                      secondary: const Icon(Icons.nightlight_round, color: AppColors.primary),
                      title: Text('وضع رمضان', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        'من منتصف شعبان إلى العيد: عدّاد السحور والإفطار في الرئيسية، والإمساكية، وتنبيه الإفطار عند المغرب',
                        style: AppTypography.cairo(fontSize: 12),
                      ),
                      value: _ramadanMode,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _ramadanMode = val);
                        final storage = await StorageService.getInstance();
                        await storage.setRamadanModeEnabled(val);
                        await SystemNotificationService.instance.scheduleUpcomingPrayerAlarms();
                      },
                    ),
                    ListTile(
                      key: const ValueKey('open_imsakiya'),
                      enabled: _ramadanMode,
                      leading: const Icon(Icons.calendar_month_rounded, color: AppColors.primary),
                      title: Text('إمساكية رمضان وتذكير السحور', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('مواعيد الشهر كاملاً، وتذكير قبل الفجر، وختمة رمضان', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.chevron_left_rounded),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ImsakiyaScreen()),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.view_carousel_rounded, color: AppColors.primary),
                      title: Text('شريط الأذكار في الرئيسية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('ذِكر يتبدّل داخل التطبيق فقط، دون إشعارات', style: AppTypography.cairo(fontSize: 12)),
                      value: _floatingAthkar,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _floatingAthkar = val);
                        final storage = await StorageService.getInstance();
                        await storage.setFloatingAthkarEnabled(val);
                      },
                    ),
                    if (_floatingAthkar) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'تبديل الذِّكر في الشريط: كل ${ArabicUtils.toArabicDigits(_floatingInterval)} دقيقة',
                              style: AppTypography.cairo(fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                            Slider(
                              value: _floatingInterval.toDouble(),
                              min: 5,
                              max: 60,
                              divisions: 11,
                              label: '${ArabicUtils.toArabicDigits(_floatingInterval)} دقيقة',
                              activeColor: AppColors.primary,
                              onChanged: (val) async {
                                final intVal = val.round();
                                setState(() => _floatingInterval = intVal);
                                final storage = await StorageService.getInstance();
                                await storage.setFloatingInterval(intVal);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 1),
                    SwitchListTile(
                      key: const ValueKey('athkar_notifications_switch'),
                      secondary: const Icon(Icons.notifications_active_rounded, color: AppColors.primary),
                      title: Text('إشعارات أذكار دورية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        _athkarNotifications
                            ? 'إشعار بذِكر كل ${_athkarIntervalLabel(_athkarNotificationInterval)} أثناء عمل التطبيق'
                            : 'متوقفة. عند تفعيلها يصل إشعار بذِكر على فترات تختارها',
                        style: AppTypography.cairo(fontSize: 12),
                      ),
                      value: _athkarNotifications,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _athkarNotifications = val);
                        final storage = await StorageService.getInstance();
                        await storage.setAthkarNotificationsEnabled(val);
                        // Count the interval from now, not from an old send.
                        await storage.setLastSystemDhikrNotificationMs(0);
                      },
                    ),
                    if (_athkarNotifications)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final m in StorageService.athkarNotificationIntervals)
                              ChoiceChip(
                                label: Text(
                                  _athkarIntervalLabel(m),
                                  style: AppTypography.cairo(fontSize: 11.5),
                                ),
                                selected: _athkarNotificationInterval == m,
                                selectedColor: AppColors.primary.withValues(alpha: 0.2),
                                onSelected: (_) async {
                                  setState(() => _athkarNotificationInterval = m);
                                  final storage = await StorageService.getInstance();
                                  await storage.setAthkarNotificationIntervalMinutes(m);
                                },
                              ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.send_rounded, color: AppColors.goldDark),
                      title: Text('اختبار إشعار وصوت الأذان الآن', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('لاختبار ظهور إشعار سَكِينة وسماع صوت الأذان المختار', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () async {
                        final sent = await SystemNotificationService.instance.sendTestNotification();
                        final storage = await StorageService.getInstance();
                        // The Dhuhr alert, as it would sound (a full adhan
                        // shows its stop button at the top of the screen).
                        final spec = storage.prayerAlertSpec('Dhuhr');
                        if (spec != null) {
                          await SystemNotificationService.playAlertSound(
                            spec,
                            title: 'اختبار صوت الأذان',
                          );
                        }
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              sent
                                  ? 'تم إرسال إشعار النظام بنجاح إلى ${SystemNotificationService.platformDisplayName}'
                                  : 'تعذّر عرض إشعار نظام أصلي على هذه البيئة (سيتم استخدام التنبيه الداخلي)',
                              style: AppTypography.cairo(),
                            ),
                            backgroundColor: sent ? AppColors.success : AppColors.primary,
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'الختمة والسلاسل والنسخ الاحتياطي',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.auto_stories_rounded, color: AppColors.primary),
                      title: Text('فتح مُخطّط الختمة وسجل الالتزام', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('تنظيم الورد اليومي ومتابعة آخر ٢٨ يوماً', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const KhatmahScreen()),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.backup_rounded, color: AppColors.primary),
                      title: Text('تصدير نسخة احتياطية (JSON)', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        BackupFileService.usesSystemPicker
                            ? 'حفظ الفواصل والملاحظات وخطة الختمة والإعدادات في ملف تختار مكانه'
                            : 'حفظ الفواصل والملاحظات وخطة الختمة والإعدادات في «المستندات/Sakeenah»',
                        style: AppTypography.cairo(fontSize: 12),
                      ),
                      trailing: const Icon(Icons.download_rounded, size: 18),
                      onTap: _exportBackup,
                    ),
                    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.share_rounded, color: AppColors.primary),
                        title: Text('مشاركة النسخة الاحتياطية نصياً', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                        subtitle: Text('إرسال بيانات النسخة الاحتياطية عبر التطبيقات', style: AppTypography.cairo(fontSize: 12)),
                        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                        onTap: () async {
                          final storage = await StorageService.getInstance();
                          final jsonStr = storage.exportBackupJson();
                          final ok = await CardExporter.shareText(
                            'نسخة سَكِينة الاحتياطية',
                            jsonStr,
                          );
                          if (!ok && context.mounted) {
                            await Clipboard.setData(ClipboardData(text: jsonStr));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('تم نسخ النسخة الاحتياطية للحافظة', style: AppTypography.cairo()),
                                backgroundColor: AppColors.primary,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.restore_rounded, color: AppColors.goldDark),
                      title: Text('استعادة نسخة احتياطية (JSON)', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('من ملف نسخة احتياطية أو بلصق محتواها', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.upload_rounded, size: 18),
                      onTap: _importBackup,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.restore_page_rounded, color: AppColors.warning),
                      title: Text('بدء ختمة جديدة من البداية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('موضع القراءة وخطة الختمة يبدآن من الفاتحة', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('تأكيد بدء ختمة جديدة', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                            content: Text(
                              'سيعود موضع القراءة ومتابعة الورد إلى أول المصحف (الفاتحة، صفحة ١). وإن كانت لديك خطة ختمة فستبدأ من اليوم بالمدة نفسها، ويبقى سجل الأيام السابقة كما هو.',
                              style: AppTypography.cairo(),
                            ),
                            actions: [
                              TextButton(
                                child: Text('إلغاء', style: AppTypography.cairo()),
                                onPressed: () => Navigator.pop(ctx, false),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                                child: Text('نعم، ابدأ', style: AppTypography.cairo(color: Colors.white)),
                                onPressed: () => Navigator.pop(ctx, true),
                              ),
                            ],
                          ),
                        );

                        if (confirmed == true) {
                          final storage = await StorageService.getInstance();
                          await storage.restartKhatmahFromBeginning();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('تمت إعادة ضبط الختمة بنجاح، جعلها الله مباركة.', style: AppTypography.cairo()),
                                backgroundColor: AppColors.primary,
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'التحديثات والإصدار',
                style: AppTypography.cairo(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: AppColors.goldDark,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Column(
                  children: [
                    SwitchListTile(
                      secondary: const Icon(Icons.update_rounded, color: AppColors.primary),
                      title: Text('التحقق التلقائي من التحديثات', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('إشعارك تلقائياً عند صدور نسخة جديدة', style: AppTypography.cairo(fontSize: 12)),
                      value: _autoCheckUpdates,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _autoCheckUpdates = val);
                        final storage = await StorageService.getInstance();
                        await storage.setAutoCheckUpdates(val);
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: _isCheckingUpdate
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
                            )
                          : Icon(
                              _cachedAvailableUpdate != null
                                  ? Icons.new_releases_rounded
                                  : Icons.system_update_alt_rounded,
                              color: _cachedAvailableUpdate != null
                                  ? AppColors.gold
                                  : AppColors.primary,
                            ),
                      title: Text(
                        _cachedAvailableUpdate != null
                            ? 'يتوفر تحديث جديد!'
                            : 'التحقق من وجود تحديثات الآن',
                        style: AppTypography.cairo(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        _formatLastCheckSubtitle(),
                        style: AppTypography.cairo(
                          fontSize: 12,
                          color: _cachedAvailableUpdate != null ? AppColors.goldDark : null,
                        ),
                      ),
                      trailing: _cachedAvailableUpdate != null
                          ? Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.gold.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'تحديث',
                                style: AppTypography.cairo(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.goldDark,
                                ),
                              ),
                            )
                          : const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: _isCheckingUpdate ? null : _checkForUpdatesManually,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppColors.islamicGradient,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                ),
                child: Column(
                  children: [
                    Text(
                      'تطبيق سَكينة • الإصدار النوعي ${ArabicUtils.toArabicDigits(UpdateService.currentVersion)}',
                      textAlign: TextAlign.center,
                      style: AppTypography.amiri(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: AppColors.goldLight,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'المصحف الشريف الذكي والأذكار العائمة متعدد المنصات\nصدقة جارية، لا تنسونا ووالدينا من صالح دعائكم',
                      textAlign: TextAlign.center,
                      style: AppTypography.cairo(
                        fontSize: 12,
                        color: Colors.white70,
                        height: 1.6,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'الإصدار ${UpdateService.currentVersion} (${UpdateService.platformName})',
                      style: AppTypography.cairo(
                        fontSize: 10,
                        color: AppColors.goldLight.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog();

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

/// Returns the backup's JSON text: read from a picked file (Android), a
/// backup found on disk (desktop), a pasted file path, or pasted text.
class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  late final TextEditingController _controller;
  late final Future<List<BackupFileEntry>> _foundBackups;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _foundBackups = BackupFileService.listBackups();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await BackupFileService.pickBackupText();
      if (!mounted) return;
      if (text != null) {
        Navigator.pop(context, text);
        return;
      }
      setState(() => _busy = false);
    } on BackupReadException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'تعذّرت قراءة الملف المختار.';
      });
    }
  }

  Future<void> _useFile(String path) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final text = await BackupFileService.readBackupFile(path);
    if (!mounted) return;
    if (text != null) {
      Navigator.pop(context, text);
      return;
    }
    setState(() {
      _busy = false;
      _error = 'تعذّرت قراءة الملف: ${path.trim()}';
    });
  }

  Future<void> _submit() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;
    // A pasted path to the .json file works as well as its content.
    if (!raw.startsWith('{') && raw.toLowerCase().replaceAll('"', '').endsWith('.json')) {
      await _useFile(raw);
      return;
    }
    Navigator.pop(context, raw);
  }

  String _formatEntry(BackupFileEntry e) {
    final d = e.modified;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        'استعادة نسخة احتياطية (JSON)',
        style: AppTypography.cairo(fontWeight: FontWeight.bold),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (BackupFileService.usesSystemPicker) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: _busy ? null : _pickFile,
                    icon: const Icon(Icons.folder_open_rounded),
                    label: Text('اختيار ملف النسخة الاحتياطية',
                        style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 12),
                ],
                FutureBuilder<List<BackupFileEntry>>(
                  future: _foundBackups,
                  builder: (context, snap) {
                    final list = snap.data ?? const <BackupFileEntry>[];
                    if (list.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('نسخ احتياطية على هذا الجهاز:',
                            style: AppTypography.cairo(
                                fontSize: 12.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        for (final e in list.take(6))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.description_outlined,
                                color: AppColors.primary),
                            title: Text(
                              ArabicUtils.toArabicDigits(_formatEntry(e)),
                              style: AppTypography.cairo(
                                  fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              e.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: AppTypography.cairo(fontSize: 10.5),
                            ),
                            onTap: _busy ? null : () => _useFile(e.path),
                          ),
                        const Divider(height: 16),
                      ],
                    );
                  },
                ),
                TextField(
                  controller: _controller,
                  maxLines: 6,
                  decoration: InputDecoration(
                    hintText: BackupFileService.usesSystemPicker
                        ? 'أو الصق محتوى النسخة الاحتياطية هنا...'
                        : 'أو الصق محتوى النسخة الاحتياطية، أو مسار ملفها (.json)...',
                    hintStyle: AppTypography.cairo(fontSize: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      style: AppTypography.cairo(
                          fontSize: 12, color: AppColors.error)),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('إلغاء', style: AppTypography.cairo()),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: _busy ? null : _submit,
          child: Text('استعادة', style: AppTypography.cairo(color: Colors.white)),
        ),
      ],
    );
  }
}
