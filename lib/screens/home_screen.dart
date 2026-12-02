import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../core/theme/app_colors.dart';
import '../core/services/prayer_times_service.dart';
import '../core/services/storage_service.dart';
import '../core/services/system_notification_service.dart';
import '../core/services/update_service.dart';
import '../core/utils/arabic_numbers.dart';
import '../data/athkar_data.dart';
import '../data/quran_data.dart';
import '../data/locations_data.dart';
import '../models/app_update_info.dart';
import '../models/location_model.dart';
import 'widgets/islamic_header_card.dart';
import 'widgets/wird_rings_card.dart';
import 'widgets/floating_athkar_banner.dart';
import 'widgets/update_dialog.dart';
import 'quran/quran_index_screen.dart';
import 'quran/surah_reader_screen.dart';
import 'quran/ayah_card_screen.dart';
import 'athkar/athkar_categories_screen.dart';
import 'athkar/athkar_reader_screen.dart';
import 'masbaha/masbaha_screen.dart';
import 'prayers/prayers_screen.dart';
import 'settings/settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final Function(bool isDark)? onThemeChanged;

  const HomeScreen({super.key, this.onThemeChanged});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentNavIndex = 0;
  bool _morningDone = false;
  bool _eveningDone = false;
  int _quranPages = 0;
  int _tasbihCount = 0;
  int _bookmarkSurah = 1;
  int _bookmarkAyah = 1;
  bool _floatingAthkarEnabled = true;
  int _floatingIntervalMinutes = 15;
  LocationModel _currentLocation = LocationsData.allLocations.first;
  PrayerTimeItem? _nextPrayer;
  AppUpdateInfo? _availableUpdate;
  bool _updateBannerDismissed = false;

  @override
  void initState() {
    super.initState();
    _loadState();
    _checkUpdatesQuietly();
    SystemNotificationService.instance.onInAppFallbackNotification = (title, body) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$title\n$body', style: GoogleFonts.cairo()),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    };
    SystemNotificationService.instance.attach();
  }

  @override
  void dispose() {
    SystemNotificationService.instance.onInAppFallbackNotification = null;
    SystemNotificationService.instance.detach();
    super.dispose();
  }

  Future<void> _checkUpdatesQuietly() async {
    final result = await UpdateService.checkForUpdates(force: false);
    if (!mounted) return;
    if (!result.hasUpdate || result.updateInfo == null) {
      if (_availableUpdate != null) {
        setState(() => _availableUpdate = null);
      }
      return;
    }
    final shouldShow = await UpdateService.shouldAutoPrompt(result.updateInfo!);
    if (!mounted) return;
    setState(() {
      _availableUpdate = shouldShow ? result.updateInfo : null;
    });
  }

  Future<void> _loadState() async {
    final storage = await StorageService.getInstance();
    final country = storage.selectedCountry;
    final city = storage.selectedCity;
    final governorate = storage.selectedGovernorate;
    final loc = LocationsData.getLocation(country, city, governorate);
    if (!mounted) return;
    setState(() {
      _currentLocation = loc;
      _morningDone = storage.morningWirdDone;
      _eveningDone = storage.eveningWirdDone;
      _quranPages = storage.dailyQuranPages;
      _tasbihCount = storage.dailyTasbihCount;
      _bookmarkSurah = storage.bookmarkSurah;
      _bookmarkAyah = storage.bookmarkAyah;
      _floatingAthkarEnabled = storage.floatingAthkarEnabled;
      _floatingIntervalMinutes = storage.floatingIntervalMinutes;
    });

    final prayers = await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
    if (!mounted || prayers.isEmpty) return;
    setState(() {
      _nextPrayer = prayers.firstWhere((p) => p.isNext, orElse: () => prayers.first);
    });
  }

  void _openBookmarkReader() {
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == _bookmarkSurah,
      orElse: () => QuranData.allSurahs.first,
    );
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SurahReaderScreen(surah: surah, initialAyah: _bookmarkAyah),
      ),
    ).then((_) => _loadState());
  }

  void _openDailyAyahCard() {
    final surah = QuranData.allSurahs[12]; // Ar-Ra'd (Surah 13)
    const ayah = QuranData.dailyHeartTranquilityAyah;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AyahCardScreen(ayah: ayah, surah: surah),
      ),
    );
  }

  void _openAyahCardMaker() {
    final surah = QuranData.allSurahs[1]; // Al-Baqarah (Surah 2)
    const ayah = QuranData.ayatAlKursi;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AyahCardScreen(ayah: ayah, surah: surah),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final pages = [
      _buildHomeDashboard(context),
      const QuranIndexScreen(),
      const AthkarCategoriesScreen(),
      const MasbahaScreen(),
      const PrayersScreen(),
    ];

    return Scaffold(
      appBar: _currentNavIndex == 0
          ? AppBar(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.spa_rounded, color: AppColors.gold, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'سَكِينة',
                    style: GoogleFonts.amiri(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: AppColors.goldLight,
                    ),
                  ),
                ],
              ),
              centerTitle: true,
              actions: [
                IconButton(
                  icon: Icon(
                    isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                    color: AppColors.goldLight,
                  ),
                  tooltip: 'تبديل المظهر',
                  onPressed: () async {
                    final storage = await StorageService.getInstance();
                    final newDark = !isDark;
                    await storage.setDarkMode(newDark);
                    widget.onThemeChanged?.call(newDark);
                  },
                ),
                IconButton(
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.settings_outlined, color: AppColors.goldLight),
                      if (_availableUpdate != null)
                        const Positioned(
                          top: -2,
                          right: -2,
                          child: CircleAvatar(
                            radius: 4.5,
                            backgroundColor: AppColors.primaryAccent,
                          ),
                        ),
                    ],
                  ),
                  tooltip: _availableUpdate != null
                      ? 'الإعدادات • يتوفر تحديث (${_availableUpdate!.version})'
                      : 'الإعدادات',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(onThemeChanged: widget.onThemeChanged),
                      ),
                    ).then((_) {
                      _loadState();
                      _checkUpdatesQuietly();
                    });
                  },
                ),
              ],
            )
          : null,
      body: pages[_currentNavIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentNavIndex,
        onDestinationSelected: (idx) {
          setState(() => _currentNavIndex = idx);
          _loadState();
        },
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        indicatorColor: (isDark ? AppColors.gold : AppColors.primary).withValues(alpha: 0.18),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: isDark ? AppColors.goldLight : AppColors.primary),
            label: 'الرئيسية',
          ),
          NavigationDestination(
            icon: const Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded, color: isDark ? AppColors.goldLight : AppColors.primary),
            label: 'المصحف',
          ),
          NavigationDestination(
            icon: const Icon(Icons.volunteer_activism_outlined),
            selectedIcon: Icon(Icons.volunteer_activism_rounded, color: isDark ? AppColors.goldLight : AppColors.primary),
            label: 'الأذكار',
          ),
          NavigationDestination(
            icon: const Icon(Icons.fingerprint_outlined),
            selectedIcon: Icon(Icons.fingerprint_rounded, color: isDark ? AppColors.goldLight : AppColors.primary),
            label: 'السبحة',
          ),
          NavigationDestination(
            icon: const Icon(Icons.access_time_outlined),
            selectedIcon: Icon(Icons.access_time_filled_rounded, color: isDark ? AppColors.goldLight : AppColors.primary),
            label: 'المواقيت',
          ),
        ],
      ),
    );
  }

  Widget _buildHomeDashboard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return RefreshIndicator(
      onRefresh: _loadState,
      color: AppColors.primary,
      child: ListView(
        children: [
          // 0. Available App Update Banner (when newer release is found)
          if (_availableUpdate != null && !_updateBannerDismissed)
            _buildUpdateBanner(context, _availableUpdate!, isDark),
          // 1. Grand Islamic Hero Card
          IslamicHeaderCard(
            location: _currentLocation,
            nextPrayerOverride: _nextPrayer,
            bookmarkSurahNumber: _bookmarkSurah,
            bookmarkAyahNumber: _bookmarkAyah,
            onBookmarkResume: _openBookmarkReader,
            onAyahTap: _openDailyAyahCard,
          ),
          // 2. Periodic Floating Athkar Banner
          if (_floatingAthkarEnabled)
            FloatingAthkarBanner(intervalMinutes: _floatingIntervalMinutes),
          // 3. Daily Wird Rings Tracker
          WirdRingsCard(
            morningDone: _morningDone,
            eveningDone: _eveningDone,
            quranPages: _quranPages,
            tasbihCount: _tasbihCount,
            onRefresh: _loadState,
            onMorningTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AthkarReaderScreen(
                    title: 'أذكار الصباح',
                    athkarList: AthkarData.morningAthkar,
                    categoryKey: 'morning',
                  ),
                ),
              ).then((_) => _loadState());
            },
            onEveningTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AthkarReaderScreen(
                    title: 'أذكار المساء',
                    athkarList: AthkarData.eveningAthkar,
                    categoryKey: 'evening',
                  ),
                ),
              ).then((_) => _loadState());
            },
            onQuranTap: () => setState(() => _currentNavIndex = 1),
            onTasbihTap: () => setState(() => _currentNavIndex = 3),
          ),
          const SizedBox(height: 12),
          // 4. Quick Access Features Grid Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'المحاور والخدمات الرئيسية',
                  style: GoogleFonts.cairo(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primary,
                  ),
                ),
                Text(
                  'اختر قسماً',
                  style: GoogleFonts.cairo(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // 5. Quick Features Grid (2 columns)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
              childAspectRatio: 1.25,
              children: [
                _buildFeatureCard(
                  context,
                  title: 'المصحف الشريف',
                  subtitle: '١١٤ سورة مع التفسير والتلاوة',
                  icon: Icons.menu_book_rounded,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0F382C), Color(0xFF165342)],
                  ),
                  onTap: () => setState(() => _currentNavIndex = 1),
                ),
                _buildFeatureCard(
                  context,
                  title: 'حصن المسلم',
                  subtitle: 'أذكار الصباح والمساء والنوم',
                  icon: Icons.shield_rounded,
                  gradient: const LinearGradient(
                    colors: [Color(0xFFD97706), Color(0xFFB45309)],
                  ),
                  onTap: () => setState(() => _currentNavIndex = 2),
                ),
                _buildFeatureCard(
                  context,
                  title: 'السبحة الذكية',
                  subtitle: 'تسبيح وأوراد يومية تفاعلية',
                  icon: Icons.fingerprint_rounded,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF059669), Color(0xFF047857)],
                  ),
                  onTap: () => setState(() => _currentNavIndex = 3),
                ),
                _buildFeatureCard(
                  context,
                  title: 'مواقيت الصلاة',
                  subtitle: 'أوقات الصلوات والقبلة',
                  icon: Icons.mosque_rounded,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                  ),
                  onTap: () => setState(() => _currentNavIndex = 4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // 6. Ayah Card Maker Callout Banner
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [const Color(0xFF2E2211), const Color(0xFF191206)]
                    : [const Color(0xFFFFFBEB), const Color(0xFFFEF3C7)],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.gold.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.gold.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.style_rounded, color: AppColors.goldDark, size: 28),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'صانع بطاقات الآيات والتدبر',
                        style: GoogleFonts.cairo(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'حوّل الآيات إلى بطاقات إسلامية مصورة للمشاركة',
                        style: GoogleFonts.cairo(
                          fontSize: 12,
                          color: isDark ? Colors.white70 : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.goldLight,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _openAyahCardMaker,
                  child: Text('صمّم بطاقة', style: GoogleFonts.cairo(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildFeatureCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required Gradient gradient,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.cairo(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.cairo(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateBanner(
    BuildContext context,
    AppUpdateInfo update,
    bool isDark,
  ) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF15382C), const Color(0xFF0E241C)]
              : [const Color(0xFFEAF7F1), const Color(0xFFF6FBF8)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryAccent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primaryAccent.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.system_update_rounded,
              color: AppColors.primaryAccent,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'يتوفر تحديث جديد (${ArabicUtils.toArabicDigits(update.version)})',
                  style: GoogleFonts.cairo(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                  ),
                ),
                Text(
                  'اضغط لعرض المزايا وتنزيل النسخة الجديدة',
                  style: GoogleFonts.cairo(
                    fontSize: 11,
                    color: isDark ? Colors.white70 : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () {
              UpdateDialog.show(
                context,
                update,
                onSkipped: () {
                  if (mounted) {
                    setState(() {
                      _availableUpdate = null;
                    });
                  }
                },
              );
            },
            child: Text(
              'تحديث',
              style: GoogleFonts.cairo(
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.goldLight : AppColors.primary,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: 'إخفاء',
            onPressed: () => setState(() => _updateBannerDismissed = true),
          ),
        ],
      ),
    );
  }
}
