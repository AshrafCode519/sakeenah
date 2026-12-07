import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services/audio_service.dart';
import '../core/services/desktop_window_service.dart';
import '../core/services/home_widget_service.dart';
import '../core/services/prayer_times_service.dart';
import '../core/services/quran_15_lines_service.dart';
import '../core/services/ramadan_service.dart';
import '../core/services/storage_service.dart';
import '../core/services/system_notification_service.dart';
import '../core/services/update_service.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';
import '../core/utils/arabic_numbers.dart';
import '../data/athkar_data.dart';
import '../data/daily_ayat.dart';
import '../data/locations_data.dart';
import '../data/quran_data.dart';
import '../models/app_update_info.dart';
import '../models/ayah_model.dart';
import '../models/location_model.dart';
import 'athkar/athkar_categories_screen.dart';
import 'athkar/athkar_reader_screen.dart';
import 'khatmah/khatmah_screen.dart';
import 'masbaha/masbaha_screen.dart';
import 'prayers/prayers_screen.dart';
import 'quran/ayah_card_screen.dart';
import 'quran/quran_index_screen.dart';
import 'quran/surah_reader_screen.dart';
import 'ramadan/imsakiya_screen.dart';
import 'ramadan/ramadan_card.dart';
import 'settings/settings_screen.dart';
import 'widgets/first_run_flow.dart';
import 'widgets/floating_athkar_banner.dart';
import 'widgets/islamic_header_card.dart';
import 'widgets/mini_audio_bar.dart';
import 'widgets/update_dialog.dart';
import 'widgets/wird_rings_card.dart';

class HomeScreen extends StatefulWidget {
  final Function(bool isDark)? onThemeChanged;

  const HomeScreen({super.key, this.onThemeChanged});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _currentNavIndex = 0;
  bool _morningDone = false;
  bool _eveningDone = false;
  int _quranPages = 0;
  int _tasbihCount = 0;
  int _streakDays = 0;
  int? _khatmahPercent;
  int _bookmarkSurah = 1;
  int _bookmarkAyah = 1;

  /// Where "continue reading" opens: the last page the reader showed, or the
  /// bookmark if the reader was never opened.
  int? _resumePage;
  bool _floatingAthkarEnabled = true;
  int _floatingIntervalMinutes = 15;
  int _hijriOffsetDays = 0;
  bool _ramadanMode = true;
  LocationModel _currentLocation = LocationsData.allLocations.first;
  PrayerTimeItem? _nextPrayer;
  List<PrayerTimeItem> _todayPrayers = const [];
  List<PrayerTimeItem> _tomorrowPrayers = const [];
  String _prayersDateKey = '';
  String _prayersPlaceKey = '';
  bool _fetchingTomorrow = false;
  AyahModel _dailyAyah = QuranData.dailyHeartTranquilityAyah;
  AppUpdateInfo? _availableUpdate;
  bool _updateBannerDismissed = false;

  /// Keeps the next-prayer pill and the Hijri date current while the home
  /// screen stays open.
  Timer? _clockTimer;

  /// Tabs opened so far. They stay alive (scroll, search, counters) when
  /// another tab is shown, and are only built on first visit.
  final Set<int> _visitedTabs = {0};

  @override
  void initState() {
    super.initState();
    _loadState();
    _checkUpdatesQuietly();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) => _tickClock());
    DesktopWindowService.navigationRefreshTick
        .addListener(_onDesktopNavigationReturn);
    SystemNotificationService.instance.onInAppFallbackNotification =
        (title, body) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$title\n$body', style: AppTypography.cairo()),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    };
    SystemNotificationService.instance.attach();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      FirstRunFlow.run(context, onLocationChanged: _loadState);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Keeps the 30-day alarm plan rolling for apps left in the background.
      SystemNotificationService.instance.refreshAlarmsIfStale();
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    DesktopWindowService.navigationRefreshTick
        .removeListener(_onDesktopNavigationReturn);
    SystemNotificationService.instance.onInAppFallbackNotification = null;
    SystemNotificationService.instance.detach();
    super.dispose();
  }

  void _onDesktopNavigationReturn() {
    if (!mounted) return;
    _loadState();
    _checkUpdatesQuietly();
  }

  Future<void> _checkUpdatesQuietly() async {
    final result = await UpdateService.checkForUpdates(force: false);
    if (!mounted) return;
    if (!result.hasUpdate || result.updateInfo == null) {
      DesktopWindowService.availableUpdate.value = null;
      if (_availableUpdate != null) {
        setState(() => _availableUpdate = null);
      }
      return;
    }
    final shouldShow = await UpdateService.shouldAutoPrompt(result.updateInfo!);
    final storage = await StorageService.getInstance();
    if (!mounted) return;
    DesktopWindowService.availableUpdate.value =
        shouldShow ? result.updateInfo : null;
    setState(() {
      _availableUpdate = shouldShow ? result.updateInfo : null;
      // Closed once for this version: stays closed after a restart. A newer
      // version shows the banner again.
      _updateBannerDismissed = shouldShow &&
          storage.dismissedUpdateBannerVersion == result.updateInfo!.version;
    });
  }

  Future<void> _dismissUpdateBanner(AppUpdateInfo update) async {
    setState(() => _updateBannerDismissed = true);
    final storage = await StorageService.getInstance();
    await storage.setDismissedUpdateBannerVersion(update.version);
  }

  /// Every 30 s: a new day reloads everything; otherwise the next prayer is
  /// recomputed (which also rebuilds the Hijri date when Maghrib passes).
  void _tickClock() {
    if (!mounted) return;
    final now = PrayerTimesService.nowInLocation(_currentLocation);
    final dayKey = '${now.year}-${now.month}-${now.day}';
    if (_prayersDateKey.isNotEmpty && dayKey != _prayersDateKey) {
      _loadState();
      return;
    }
    if (_todayPrayers.isEmpty) return;
    _ensureTomorrowAfterIsha(now);
    final next = PrayerTimesService.upcomingPrayer(
      _todayPrayers,
      now,
      tomorrow: _tomorrowPrayers,
    );
    final changed = next?.nameEnglish != _nextPrayer?.nameEnglish ||
        next?.time != _nextPrayer?.time;
    // The Ramadan card counts down to suhoor / iftar, so it is rebuilt on
    // every tick while it shows a countdown.
    final ramadanCountdown = _ramadanStatus(now)?.target != null;
    if (changed || ramadanCountdown) {
      setState(() => _nextPrayer = next);
    }
  }

  RamadanStatus? _ramadanStatus(DateTime cityNow) {
    if (!_ramadanMode || _todayPrayers.isEmpty) return null;
    return RamadanService.statusAt(
      cityNow,
      today: _todayPrayers,
      tomorrow: _tomorrowPrayers.isEmpty ? null : _tomorrowPrayers,
      offsetDays: _hijriOffsetDays,
    );
  }

  void _openImsakiya() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ImsakiyaScreen()),
    ).then((_) => _loadState());
  }

  Future<void> _ensureTomorrowAfterIsha(DateTime now) async {
    if (_fetchingTomorrow || _tomorrowPrayers.isNotEmpty) return;
    if (_todayPrayers.any((p) => p.time.isAfter(now))) return;
    _fetchingTomorrow = true;
    try {
      final loc = _currentLocation;
      final placeKey = _prayersPlaceKey;
      final tomorrow = await PrayerTimesService.tomorrowPrayerTimes(loc);
      if (!mounted || placeKey != _prayersPlaceKey) return;
      setState(() {
        _tomorrowPrayers = tomorrow;
        _nextPrayer = PrayerTimesService.upcomingPrayer(
          _todayPrayers,
          PrayerTimesService.nowInLocation(loc),
          tomorrow: tomorrow,
        );
      });
    } catch (_) {
    } finally {
      _fetchingTomorrow = false;
    }
  }

  Future<void> _loadState() async {
    final storage = await StorageService.getInstance();
    final baseLoc = storage.getCustomLocation() ??
        LocationsData.getLocation(
          storage.selectedCountry,
          storage.selectedCity,
          storage.selectedGovernorate,
        );
    final loc = PrayerTimesService.applyMethodOverride(
      baseLoc,
      storage.prayerCalculationMethodOverride,
    );
    final khatmah = storage.getKhatmahPlan();
    final streak = storage.getCurrentStreakDays();

    await SystemNotificationService.instance.syncDesktopTrayBehavior();

    if (!mounted) return;
    setState(() {
      _currentLocation = loc;
      _morningDone = storage.morningWirdDone;
      _eveningDone = storage.eveningWirdDone;
      _quranPages = storage.dailyQuranPages;
      _tasbihCount = storage.dailyTasbihCount;
      _streakDays = streak;
      _khatmahPercent = (khatmah != null && khatmah.isActive)
          ? (khatmah.progressRatio * 100).round()
          : null;
      _resumePage = storage.lastReadPage;
      if (_resumePage != null) {
        final start =
            Quran15LinesService.pageStarts[(_resumePage! - 1).clamp(0, 603)];
        _bookmarkSurah = start[0];
        _bookmarkAyah = start[1];
      } else {
        _bookmarkSurah = storage.bookmarkSurah;
        _bookmarkAyah = storage.bookmarkAyah;
      }
      _floatingAthkarEnabled = storage.floatingAthkarEnabled;
      _floatingIntervalMinutes = storage.floatingIntervalMinutes;
      _hijriOffsetDays = storage.hijriOffsetDays;
      _ramadanMode = storage.ramadanModeEnabled;
    });

    final prayers = await PrayerTimesService.fetchPrayerTimesWithFallback(loc);
    if (!mounted || prayers.isEmpty) return;
    final now = PrayerTimesService.nowInLocation(loc);
    final dayKey = '${now.year}-${now.month}-${now.day}';
    final placeKey = '${loc.latitude},${loc.longitude},${loc.methodId}';
    setState(() {
      if (dayKey != _prayersDateKey || placeKey != _prayersPlaceKey) {
        _tomorrowPrayers = const [];
      }
      _todayPrayers = prayers;
      _prayersDateKey = dayKey;
      _prayersPlaceKey = placeKey;
      _nextPrayer = PrayerTimesService.upcomingPrayer(
        prayers,
        now,
        tomorrow: _tomorrowPrayers,
      );
      _dailyAyah = DailyAyat.ayahFor(now);
    });
    _ensureTomorrowAfterIsha(now);
    HomeWidgetService.syncDhikrFromWidgets().then((_) {
      HomeWidgetService.syncFromApp(
        todayPrayers: prayers,
        tomorrowPrayers: _tomorrowPrayers.isEmpty ? null : _tomorrowPrayers,
      );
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
        builder: (_) => SurahReaderScreen(
          surah: surah,
          initialAyah: _bookmarkAyah,
          initialPage: _resumePage,
        ),
      ),
    ).then((_) => _loadState());
  }

  void _openPlayingSurah() {
    final active = QuranAudioService().currentAyahPlaying.value;
    if (active == null) return;
    final ref = Quran15LinesService.getSurahAndAyahFromGlobal(active);
    final surah = QuranData.allSurahs[(ref.surahNumber - 1).clamp(0, 113)];
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SurahReaderScreen(
          surah: surah,
          initialAyah: ref.ayahNumberInSurah,
        ),
      ),
    ).then((_) => _loadState());
  }

  void _openKhatmahPlanner() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const KhatmahScreen()),
    ).then((_) => _loadState());
  }

  void _openDailyAyahCard() {
    final ayah = _dailyAyah;
    final surah = QuranData.allSurahs[(ayah.surahNumber - 1).clamp(0, 113)];
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AyahCardScreen(ayah: ayah, surah: surah),
      ),
    );
  }

  void _openAyahCardMaker() {
    final surah = QuranData.allSurahs[1];
    const ayah = QuranData.ayatAlKursi;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AyahCardScreen(ayah: ayah, surah: surah),
      ),
    );
  }

  void _selectTab(int idx) {
    if (_currentNavIndex != idx) {
      setState(() {
        _currentNavIndex = idx;
        _visitedTabs.add(idx);
      });
    }
    _loadState();
  }

  /// The tabs stay alive once opened; hidden ones have their tickers off
  /// (see TabReactivation) and are not painted.
  Widget _buildTabs(List<Widget Function()> pages) {
    return IndexedStack(
      index: _currentNavIndex,
      children: [
        for (int i = 0; i < pages.length; i++)
          TickerMode(
            enabled: i == _currentNavIndex,
            child: _visitedTabs.contains(i)
                ? pages[i]()
                : const SizedBox.shrink(),
          ),
      ],
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(onThemeChanged: widget.onThemeChanged),
      ),
    ).then((_) {
      _loadState();
      _checkUpdatesQuietly();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.of(context).size.width;
    final useDesktopRail = screenWidth >= 820;
    final extendRail = screenWidth >= 1140;

    final pages = <Widget Function()>[
      () => _buildHomeDashboard(context),
      () => const QuranIndexScreen(),
      () => const AthkarCategoriesScreen(),
      () => const MasbahaScreen(),
      () => const PrayersScreen(),
    ];

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            _selectTab(0),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            _selectTab(1),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            _selectTab(2),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            _selectTab(3),
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            _selectTab(4),
        const SingleActivator(LogicalKeyboardKey.keyB, control: true):
            _openBookmarkReader,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openKhatmahPlanner,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: (_currentNavIndex == 0 &&
                  !DesktopWindowService.supportsCustomTitleBar)
              ? AppBar(
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.spa_rounded,
                          color: AppColors.gold, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        'سَكِينة',
                        style: AppTypography.amiri(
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
                      icon: const Icon(Icons.auto_stories_rounded,
                          color: AppColors.goldLight),
                      tooltip: 'مخطط الختمة (Ctrl+K)',
                      onPressed: _openKhatmahPlanner,
                    ),
                    IconButton(
                      icon: Icon(
                        isDark
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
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
                          const Icon(Icons.settings_outlined,
                              color: AppColors.goldLight),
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
                      onPressed: _openSettings,
                    ),
                  ],
                )
              : null,
          body: useDesktopRail
              ? Row(
                  children: [
                    NavigationRail(
                      extended: extendRail,
                      selectedIndex: _currentNavIndex,
                      onDestinationSelected: _selectTab,
                      backgroundColor:
                          isDark ? AppColors.darkSurface : Colors.white,
                      indicatorColor:
                          (isDark ? AppColors.gold : AppColors.primary)
                              .withValues(alpha: 0.18),
                      selectedIconTheme: IconThemeData(
                        color: isDark ? AppColors.goldLight : AppColors.primary,
                      ),
                      selectedLabelTextStyle: AppTypography.cairo(
                        fontWeight: FontWeight.bold,
                        color: isDark ? AppColors.goldLight : AppColors.primary,
                      ),
                      unselectedLabelTextStyle: AppTypography.cairo(
                        color: AppColors.textMuted,
                      ),
                      trailing: Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: IconButton(
                              icon: const Icon(Icons.auto_stories_rounded,
                                  color: AppColors.gold),
                              tooltip: 'خطة الختمة وسجل الالتزام',
                              onPressed: _openKhatmahPlanner,
                            ),
                          ),
                        ),
                      ),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: Text('الرئيسية'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.menu_book_outlined),
                          selectedIcon: Icon(Icons.menu_book_rounded),
                          label: Text('المصحف'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.volunteer_activism_outlined),
                          selectedIcon: Icon(Icons.volunteer_activism_rounded),
                          label: Text('الأذكار'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.fingerprint_outlined),
                          selectedIcon: Icon(Icons.fingerprint_rounded),
                          label: Text('السبحة'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.access_time_outlined),
                          selectedIcon: Icon(Icons.access_time_filled_rounded),
                          label: Text('المواقيت'),
                        ),
                      ],
                    ),
                    VerticalDivider(
                      width: 1,
                      color: AppColors.gold.withValues(alpha: 0.18),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: _buildTabs(pages)),
                          MiniAudioBar(onJumpToPlayingAyah: _openPlayingSurah),
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: _buildTabs(pages)),
                    MiniAudioBar(onJumpToPlayingAyah: _openPlayingSurah),
                  ],
                ),
          bottomNavigationBar: useDesktopRail
              ? null
              : NavigationBar(
                  selectedIndex: _currentNavIndex,
                  onDestinationSelected: _selectTab,
                  backgroundColor:
                      isDark ? AppColors.darkSurface : Colors.white,
                  indicatorColor:
                      (isDark ? AppColors.gold : AppColors.primary)
                          .withValues(alpha: 0.18),
                  destinations: [
                    NavigationDestination(
                      icon: const Icon(Icons.home_outlined),
                      selectedIcon: Icon(Icons.home_rounded,
                          color: isDark ? AppColors.goldLight : AppColors.primary),
                      label: 'الرئيسية',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.menu_book_outlined),
                      selectedIcon: Icon(Icons.menu_book_rounded,
                          color: isDark ? AppColors.goldLight : AppColors.primary),
                      label: 'المصحف',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.volunteer_activism_outlined),
                      selectedIcon: Icon(Icons.volunteer_activism_rounded,
                          color: isDark ? AppColors.goldLight : AppColors.primary),
                      label: 'الأذكار',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.fingerprint_outlined),
                      selectedIcon: Icon(Icons.fingerprint_rounded,
                          color: isDark ? AppColors.goldLight : AppColors.primary),
                      label: 'السبحة',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.access_time_outlined),
                      selectedIcon: Icon(Icons.access_time_filled_rounded,
                          color: isDark ? AppColors.goldLight : AppColors.primary),
                      label: 'المواقيت',
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildHomeDashboard(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final width = MediaQuery.of(context).size.width;
    final crossAxisCount = width >= 980 ? 4 : 2;
    final cityNow = PrayerTimesService.nowInLocation(_currentLocation);
    final ramadanStatus = _ramadanStatus(cityNow);

    return RefreshIndicator(
      onRefresh: _loadState,
      color: AppColors.primary,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1080),
          child: ListView(
            children: [
              if (_availableUpdate != null && !_updateBannerDismissed)
                _buildUpdateBanner(context, _availableUpdate!, isDark),
              IslamicHeaderCard(
                location: _currentLocation,
                nextPrayerOverride: _nextPrayer,
                todayPrayers: _todayPrayers.isEmpty ? null : _todayPrayers,
                dailyAyah: _dailyAyah,
                bookmarkSurahNumber: _bookmarkSurah,
                bookmarkAyahNumber: _bookmarkAyah,
                hijriOffsetDays: _hijriOffsetDays,
                onBookmarkResume: _openBookmarkReader,
                onAyahTap: _openDailyAyahCard,
              ),
              if (ramadanStatus != null)
                RamadanHomeCard(
                  status: ramadanStatus,
                  cityNow: cityNow,
                  onTap: _openImsakiya,
                ),
              if (_floatingAthkarEnabled)
                FloatingAthkarBanner(intervalMinutes: _floatingIntervalMinutes),
              WirdRingsCard(
                morningDone: _morningDone,
                eveningDone: _eveningDone,
                quranPages: _quranPages,
                tasbihCount: _tasbihCount,
                streakDays: _streakDays,
                khatmahPercent: _khatmahPercent,
                onKhatmahTap: _openKhatmahPlanner,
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
                onQuranTap: () => _selectTab(1),
                onTasbihTap: () => _selectTab(3),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'المحاور والخدمات الرئيسية',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.cairo(
                          fontSize: 15.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppColors.goldLight : AppColors.primary,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openKhatmahPlanner,
                      icon: const Icon(Icons.insights_rounded, size: 16),
                      label: Text(
                        'الختمة والإحصائيات',
                        style: AppTypography.cairo(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: crossAxisCount == 4
                      ? 1.15
                      : (width < 420 ? 1.04 : 1.25),
                  children: [
                    _buildFeatureCard(
                      context,
                      title: 'المصحف الشريف',
                      subtitle: '١١٤ سورة • بحث فوري • تلاوة',
                      icon: Icons.menu_book_rounded,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F382C), Color(0xFF165342)],
                      ),
                      onTap: () => _selectTab(1),
                    ),
                    _buildFeatureCard(
                      context,
                      title: 'حصن المسلم',
                      subtitle: 'أذكار الصباح والمساء والنوم',
                      icon: Icons.shield_rounded,
                      gradient: const LinearGradient(
                        colors: [Color(0xFFD97706), Color(0xFFB45309)],
                      ),
                      onTap: () => _selectTab(2),
                    ),
                    _buildFeatureCard(
                      context,
                      title: 'السبحة الذكية',
                      subtitle: 'تسبيح وأوراد يومية تفاعلية',
                      icon: Icons.fingerprint_rounded,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF059669), Color(0xFF047857)],
                      ),
                      onTap: () => _selectTab(3),
                    ),
                    _buildFeatureCard(
                      context,
                      title: 'مواقيت الصلاة',
                      subtitle: 'الأذان والثلث الأخير والقبلة',
                      icon: Icons.mosque_rounded,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                      ),
                      onTap: () => _selectTab(4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _buildEgyptianRadioCard(context, isDark),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDark
                        ? [const Color(0xFF2E2211), const Color(0xFF191206)]
                        : [const Color(0xFFFFFBEB), const Color(0xFFFEF3C7)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: AppColors.gold.withValues(alpha: 0.4)),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.gold.withValues(alpha: 0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isNarrow = constraints.maxWidth < 460;
                    final infoRow = Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(
                            color: AppColors.gold.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.style_rounded,
                              color: AppColors.goldDark, size: 26),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'صانع بطاقات الآيات والتدبر',
                                style: AppTypography.cairo(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? AppColors.goldLight
                                      : AppColors.primaryDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'حوّل الآيات إلى بطاقات PNG عالية الدقة للمشاركة',
                                style: AppTypography.cairo(
                                  fontSize: 11.5,
                                  color: isDark
                                      ? Colors.white70
                                      : AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                    final actionBtn = ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: AppColors.goldLight,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _openAyahCardMaker,
                      child: Text(
                        'صمّم بطاقة',
                        style: AppTypography.cairo(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    );
                    if (isNarrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          infoRow,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: actionBtn,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: infoRow),
                        const SizedBox(width: 12),
                        actionBtn,
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEgyptianRadioCard(BuildContext context, bool isDark) {
    final audio = QuranAudioService();
    final surah = QuranData.allSurahs.firstWhere(
      (s) => s.number == _bookmarkSurah,
      orElse: () => QuranData.allSurahs.first,
    );

    return ValueListenableBuilder<bool>(
      valueListenable: audio.isLiveRadioPlaying,
      builder: (context, isLive, _) {
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: isDark
                ? const LinearGradient(
                    colors: [Color(0xFF153227), Color(0xFF0B1C16)],
                  )
                : const LinearGradient(
                    colors: [Color(0xFFF3FAF6), Color(0xFFE6F4EC)],
                  ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: 0.35),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 520;
              final headerRow = Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isLive ? Icons.podcasts_rounded : Icons.radio_rounded,
                      color: isLive ? AppColors.success : AppColors.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الإذاعة المصرية • الشيخ محمود علي البنا',
                          style: AppTypography.cairo(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'تلاوات المصحف المجود الكاملة والبث المباشر من القاهرة',
                          style: AppTypography.cairo(
                            fontSize: 11.5,
                            color: isDark ? Colors.white70 : AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final actionsWrap = Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: isDark ? AppColors.goldLight : AppColors.primary,
                      side: BorderSide(color: AppColors.gold.withValues(alpha: 0.45)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => audio.playSurahEgyptianRadio(
                      surahNumber: surah.number,
                      surahName: surah.name,
                    ),
                    child: Text(
                      'المجوّد',
                      style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isLive ? AppColors.error : AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: audio.toggleLiveEgyptianQuranRadio,
                    child: Text(
                      isLive ? 'إيقاف البث' : 'إذاعة القاهرة',
                      style: AppTypography.cairo(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              );
              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    headerRow,
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: actionsWrap,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: headerRow),
                  const SizedBox(width: 10),
                  actionsWrap,
                ],
              );
            },
          ),
        );
      },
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
                  style: AppTypography.cairo(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cairo(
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
        border: Border.all(
            color: AppColors.primaryAccent.withValues(alpha: 0.45)),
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
                  style: AppTypography.cairo(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? AppColors.goldLight : AppColors.primaryDark,
                  ),
                ),
                Text(
                  'اضغط لعرض المزايا وتنزيل النسخة الجديدة',
                  style: AppTypography.cairo(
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
                  DesktopWindowService.availableUpdate.value = null;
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
              style: AppTypography.cairo(
                fontWeight: FontWeight.bold,
                color: isDark ? AppColors.goldLight : AppColors.primary,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded,
                size: 18, color: AppColors.textMuted),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            tooltip: 'إخفاء',
            onPressed: () => _dismissUpdateBanner(update),
          ),
        ],
      ),
    );
  }
}
