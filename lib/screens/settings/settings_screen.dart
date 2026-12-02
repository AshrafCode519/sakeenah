import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/card_exporter.dart';
import '../../core/services/desktop_window_service.dart';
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
import '../widgets/update_dialog.dart';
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
  bool _systemNotificationsEnabled = true;
  bool _prayerNotificationsEnabled = true;
  bool _athanSoundEnabled = true;
  bool _qiyamReminderEnabled = false;
  bool _fastingReminderEnabled = false;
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
      _systemNotificationsEnabled = storage.systemNotificationsEnabled;
      _prayerNotificationsEnabled = storage.prayerNotificationsEnabled;
      _athanSoundEnabled = storage.athanSoundEnabled;
      _qiyamReminderEnabled = storage.qiyamReminderEnabled;
      _fastingReminderEnabled = storage.fastingReminderEnabled;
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
    await Clipboard.setData(ClipboardData(text: jsonStr));

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final savedPath = await CardExporter.savePngCard(
      Uint8List.fromList(utf8.encode(jsonStr)),
      'sakeenah_backup_$stamp.json',
    );

    final isContentUri =
        savedPath != null && savedPath.startsWith('content://');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          savedPath != null
              ? (isContentUri
                  ? 'تم حفظ النسخة الاحتياطية ونسخها للحافظة'
                  : 'تم حفظ النسخة الاحتياطية ونسخها للحافظة:\n$savedPath')
              : 'تم نسخ النسخة الاحتياطية (JSON) إلى الحافظة بنجاح',
          style: AppTypography.cairo(fontSize: 12.5),
        ),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        action: (savedPath != null && !isContentUri)
            ? SnackBarAction(
                label: 'فتح المجلد',
                textColor: Colors.white,
                onPressed: () => UpdateService.openContainingFolder(savedPath),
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
              : 'تعذّرت الاستعادة: تأكد من صحة نص النسخة الاحتياطية',
          style: AppTypography.cairo(),
        ),
        backgroundColor: ok ? AppColors.success : AppColors.error,
        behavior: SnackBarBehavior.floating,
      ),
    );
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
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.chrome_reader_mode_rounded, color: AppColors.primary),
                      title: Text('مصحف بصفحتين متقابلتين على الكمبيوتر', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('عرض صفحتين مثل المصحف الورقي في الشاشات العريضة', style: AppTypography.cairo(fontSize: 12)),
                      value: _doublePageDesktop,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _doublePageDesktop = val);
                        final storage = await StorageService.getInstance();
                        await storage.setDoublePageDesktopMushaf(val);
                      },
                    ),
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
                      subtitle: Text('انتقال تلقائي بين صفحات السورة أثناء استماع المجوّد', style: AppTypography.cairo(fontSize: 12)),
                      value: _syncPageWithSurahAudio,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _syncPageWithSurahAudio = val);
                        final storage = await StorageService.getInstance();
                        await storage.setSyncMushafPageWithSurahAudio(val);
                      },
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      secondary: const Icon(Icons.dock_rounded, color: AppColors.primary),
                      title: Text('التصغير لشريط النظام (Tray) عند الإغلاق', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('يبقي البرنامج في الخلفية لتنبيهات الأذان والأذكار على ويندوز', style: AppTypography.cairo(fontSize: 12)),
                      value: _minimizeToTray,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _minimizeToTray = val);
                        final storage = await StorageService.getInstance();
                        await storage.setMinimizeToTrayOnClose(val);
                        await SystemNotificationService.instance.syncDesktopTrayBehavior();
                      },
                    ),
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
                    SwitchListTile(
                      secondary: const Icon(Icons.volume_up_rounded, color: AppColors.primary),
                      title: Text('تشغيل نغمة التنبيه عند الأذان', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('صوت تنبيه هادئ مدمج يعمل بدون إنترنت', style: AppTypography.cairo(fontSize: 12)),
                      value: _athanSoundEnabled,
                      activeThumbColor: AppColors.primary,
                      onChanged: (val) async {
                        setState(() => _athanSoundEnabled = val);
                        final storage = await StorageService.getInstance();
                        await storage.setAthanSoundEnabled(val);
                      },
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
                      secondary: const Icon(Icons.notifications_active_rounded, color: AppColors.primary),
                      title: Text('شريط الأذكار والتنبيهات الدورية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('عرض وإرسال أذكار خفيفة دورياً دون مقاطعة العمل', style: AppTypography.cairo(fontSize: 12)),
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
                              'تكرار الظهور والتنبيه: كل ${ArabicUtils.toArabicDigits(_floatingInterval)} دقيقة',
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
                    ListTile(
                      leading: const Icon(Icons.send_rounded, color: AppColors.goldDark),
                      title: Text('اختبار إشعار وصوت الأذان الآن', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('لاختبار ظهور إشعار سَكِينة وسماع النغمة المدمجة', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () async {
                        final sent = await SystemNotificationService.instance.sendTestNotification();
                        if (_athanSoundEnabled) {
                          await QuranAudioService().playPrayerAlertSound();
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
                      subtitle: Text('حفظ الفواصل والملاحظات وخطة الختمة والإعدادات', style: AppTypography.cairo(fontSize: 12)),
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
                      subtitle: Text('استيراد بياناتك السابقة بنقرة واحدة', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.upload_rounded, size: 18),
                      onTap: _importBackup,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.restore_page_rounded, color: AppColors.warning),
                      title: Text('بدء ختمة جديدة من البداية', style: AppTypography.cairo(fontWeight: FontWeight.w600)),
                      subtitle: Text('إعادة ضبط علامة القراءة لسورة الفاتحة الآية ١', style: AppTypography.cairo(fontSize: 12)),
                      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      onTap: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text('تأكيد بدء ختمة جديدة', style: AppTypography.cairo(fontWeight: FontWeight.bold)),
                            content: Text(
                              'هل أنت متأكد من رغبتك في إعادة موضع الختمة إلى بداية المصحف الشريف؟',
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
                          await storage.saveBookmark(surah: 1, ayah: 1, page: 1);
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

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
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
      title: Text(
        'استعادة نسخة احتياطية (JSON)',
        style: AppTypography.cairo(fontWeight: FontWeight.bold),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: _controller,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: 'الصق محتوى ملف النسخة الاحتياطية JSON هنا...',
              hintStyle: AppTypography.cairo(fontSize: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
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
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text('استعادة', style: AppTypography.cairo(color: Colors.white)),
        ),
      ],
    );
  }
}
