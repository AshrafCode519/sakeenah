import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_colors.dart';
import '../../core/services/storage_service.dart';
import '../../core/services/audio_service.dart';
import '../../core/services/system_notification_service.dart';
import '../../core/services/update_service.dart';
import '../../core/utils/arabic_numbers.dart';
import '../../data/locations_data.dart';
import '../../models/app_update_info.dart';
import '../../models/location_model.dart';
import '../prayers/widgets/country_city_picker_dialog.dart';
import '../widgets/update_dialog.dart';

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
  String _selectedReciter = 'ar.alafasy';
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
    final country = storage.selectedCountry;
    final city = storage.selectedCity;
    final governorate = storage.selectedGovernorate;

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
      _selectedReciter = QuranAudioService().selectedReciter;
      _currentLocation = LocationsData.getLocation(country, city, governorate);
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
      await UpdateDialog.show(context, result.updateInfo!);
      return;
    }

    final message = result.status == UpdateCheckStatus.upToDate
        ? 'أنت تستخدم أحدث إصدار من سَكِينة (${ArabicUtils.toArabicDigits(UpdateService.currentVersion)})'
        : 'تعذّر التحقق من التحديثات، تحقق من اتصالك بالإنترنت';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.cairo()),
        backgroundColor: result.status == UpdateCheckStatus.upToDate
            ? AppColors.success
            : AppColors.warning,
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
    final formatted = DateFormat('yyyy/MM/dd HH:mm', 'en').format(dt);
    return 'الإصدار ${ArabicUtils.toArabicDigits(UpdateService.currentVersion)} • آخر فحص: $formatted';
  }

  void _openLocationPicker() {
    showDialog(
      context: context,
      builder: (ctx) => CountryCityPickerDialog(
        currentLocation: _currentLocation,
        onLocationSelected: (newLoc) {
          setState(() {
            _currentLocation = newLoc;
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text('الإعدادات والخيارات', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          // Section: General & Appearance
          Text(
            'المظهر والهوية',
            style: GoogleFonts.cairo(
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
                  title: Text('الوضع الليلي الحقيقي', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('ألوان هادئة للعين أثناء القراءة ليلاً', style: GoogleFonts.cairo(fontSize: 12)),
                  value: _isDark,
                  activeThumbColor: AppColors.primary,
                  onChanged: (val) async {
                    setState(() => _isDark = val);
                    final storage = await StorageService.getInstance();
                    await storage.setDarkMode(val);
                    widget.onThemeChanged?.call(val);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          // Section: Prayer Location
          Text(
            'مواقيت الصلاة والدولة',
            style: GoogleFonts.cairo(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.goldDark,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: const Icon(Icons.location_on_rounded, color: AppColors.primary),
              title: Text(
                _currentLocation.displayName,
                style: GoogleFonts.cairo(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'طريقة الحساب: ${_currentLocation.methodName}',
                style: GoogleFonts.cairo(fontSize: 12),
              ),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
              onTap: _openLocationPicker,
            ),
          ),
          const SizedBox(height: 20),
          // Section: Reciter Selection
          Text(
            'القارئ والتلاوات',
            style: GoogleFonts.cairo(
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
                      Text('اختيار القارئ الافتراضي:', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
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
                        child: Text(e.value, style: GoogleFonts.cairo(fontSize: 14)),
                      );
                    }).toList(),
                    onChanged: (val) async {
                      if (val != null) {
                        setState(() => _selectedReciter = val);
                        await QuranAudioService().setReciter(val);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          // Section: System Notifications & Floating Athkar
          Text(
            'نظام الإشعارات والتنبيهات (${SystemNotificationService.platformDisplayName})',
            style: GoogleFonts.cairo(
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
                  title: Text('إشعارات النظام الأصلية', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('إرسال تنبيهات الأذكار والصلوات إلى شريط النظام', style: GoogleFonts.cairo(fontSize: 12)),
                  value: _systemNotificationsEnabled,
                  activeThumbColor: AppColors.primary,
                  onChanged: (val) async {
                    setState(() => _systemNotificationsEnabled = val);
                    final storage = await StorageService.getInstance();
                    await storage.setSystemNotificationsEnabled(val);
                    if (val) {
                      await SystemNotificationService.instance.requestPermissions();
                    }
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.mosque_rounded, color: AppColors.primary),
                  title: Text('تنبيهات دخول وقت الصلاة', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('إشعار فوري عند حلول مواعيد الصلوات الخمس', style: GoogleFonts.cairo(fontSize: 12)),
                  value: _prayerNotificationsEnabled,
                  activeThumbColor: AppColors.primary,
                  onChanged: (val) async {
                    setState(() => _prayerNotificationsEnabled = val);
                    final storage = await StorageService.getInstance();
                    await storage.setPrayerNotificationsEnabled(val);
                  },
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_rounded, color: AppColors.primary),
                  title: Text('شريط الأذكار والتنبيهات الدورية', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('عرض وإرسال أذكار خفيفة دورياً دون مقاطعة العمل', style: GoogleFonts.cairo(fontSize: 12)),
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
                          style: GoogleFonts.cairo(fontSize: 13, fontWeight: FontWeight.bold),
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
                  title: Text('إرسال إشعار تجريبي الآن', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('لاختبار ظهور إشعار سَكِينة في نظام التشغيل', style: GoogleFonts.cairo(fontSize: 12)),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                  onTap: () async {
                    final sent = await SystemNotificationService.instance.sendTestNotification();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          sent
                              ? 'تم إرسال إشعار النظام بنجاح إلى ${SystemNotificationService.platformDisplayName}'
                              : 'تعذّر عرض إشعار نظام أصلي على هذه البيئة (سيتم استخدام التنبيه الداخلي)',
                          style: GoogleFonts.cairo(),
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
          // Section: Reset Khatmah
          Text(
            'إدارة الختمة والبيانات',
            style: GoogleFonts.cairo(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppColors.goldDark,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: const Icon(Icons.restore_page_rounded, color: AppColors.warning),
              title: Text('بدء ختمة جديدة من البداية', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
              subtitle: Text('إعادة ضبط علامة القراءة لسورة الفاتحة الآية ١', style: GoogleFonts.cairo(fontSize: 12)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text('تأكيد بدء ختمة جديدة', style: GoogleFonts.cairo(fontWeight: FontWeight.bold)),
                    content: Text(
                      'هل أنت متأكد من رغبتك في إعادة موضع الختمة إلى بداية المصحف الشريف؟',
                      style: GoogleFonts.cairo(),
                    ),
                    actions: [
                      TextButton(
                        child: Text('إلغاء', style: GoogleFonts.cairo()),
                        onPressed: () => Navigator.pop(ctx, false),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                        child: Text('نعم، ابدأ', style: GoogleFonts.cairo(color: Colors.white)),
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
                        content: Text('تمت إعادة ضبط الختمة بنجاح، جعلها الله مباركة.', style: GoogleFonts.cairo()),
                        backgroundColor: AppColors.primary,
                      ),
                    );
                  }
                }
              },
            ),
          ),
          const SizedBox(height: 20),
          // Section: App Updates
          Text(
            'التحديثات والإصدار',
            style: GoogleFonts.cairo(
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
                  title: Text('التحقق التلقائي من التحديثات', style: GoogleFonts.cairo(fontWeight: FontWeight.w600)),
                  subtitle: Text('إشعارك تلقائياً عند صدور نسخة جديدة', style: GoogleFonts.cairo(fontSize: 12)),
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
                    style: GoogleFonts.cairo(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    _formatLastCheckSubtitle(),
                    style: GoogleFonts.cairo(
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
                            style: GoogleFonts.cairo(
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
          // App About Card with Islamic Motif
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
                  'تطبيق سَكينة • بيان',
                  style: GoogleFonts.amiri(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppColors.goldLight,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'المصحف الشريف الذكي والأذكار العائمة متعدد المنصات\nصدقة جارية، لا تنسونا ووالدينا من صالح دعائكم',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.cairo(
                    fontSize: 12,
                    color: Colors.white70,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'الإصدار ${UpdateService.currentVersion} (${UpdateService.platformName})',
                  style: GoogleFonts.cairo(
                    fontSize: 10,
                    color: AppColors.goldLight.withValues(alpha: 0.8),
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
