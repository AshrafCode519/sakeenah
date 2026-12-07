import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/services/audio_download_manager.dart';
import 'core/services/audio_service.dart';
import 'core/services/desktop_window_service.dart';
import 'core/services/quran_15_lines_service.dart';
import 'core/services/storage_service.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_typography.dart';
import 'core/utils/arabic_numbers.dart';
import 'screens/home_screen.dart';
import 'screens/khatmah/khatmah_screen.dart';
import 'screens/settings/settings_screen.dart';
import 'screens/widgets/desktop_title_bar.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = await StorageService.getInstance();
  final isDark = storage.isDarkMode;
  unawaited(storage.pruneStaleDailyKeys());
  await QuranAudioService().init();
  await Quran15LinesService.instance.init();
  await DesktopWindowService.init();
  await DesktopWindowService.setDarkMode(isDark);

  runApp(SakeenahApp(initialIsDark: isDark));
}

class SakeenahApp extends StatefulWidget {
  final bool initialIsDark;

  const SakeenahApp({super.key, required this.initialIsDark});

  @override
  State<SakeenahApp> createState() => _SakeenahAppState();
}

class _ModalOverlayObserver extends NavigatorObserver {
  int _popupDepth = 0;

  bool get hasPopup => _popupDepth > 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) _popupDepth++;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupDepth > 0) _popupDepth--;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute && _popupDepth > 0) _popupDepth--;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PopupRoute && _popupDepth > 0) _popupDepth--;
    if (newRoute is PopupRoute) _popupDepth++;
  }
}

class _SakeenahAppState extends State<SakeenahApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();
  final _ModalOverlayObserver _modalObserver = _ModalOverlayObserver();
  late bool _isDark;
  final Set<String> _openDesktopRoutes = {};

  @override
  void initState() {
    super.initState();
    _isDark = widget.initialIsDark;
    QuranAudioService().playbackError.addListener(_onPlaybackError);
    QuranAudioService().adhanTitle.addListener(_onAdhanChanged);
    AudioDownloadManager.instance.lastResult.addListener(_onDownloadFinished);
  }

  @override
  void dispose() {
    QuranAudioService().playbackError.removeListener(_onPlaybackError);
    QuranAudioService().adhanTitle.removeListener(_onAdhanChanged);
    AudioDownloadManager.instance.lastResult
        .removeListener(_onDownloadFinished);
    super.dispose();
  }

  /// An adhan called by the app itself (desktop, or when the OS cannot show
  /// the alert) can be stopped from whichever screen is open.
  void _onAdhanChanged() {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    final title = QuranAudioService().adhanTitle.value;
    messenger.clearMaterialBanners();
    if (title == null) return;
    messenger.showMaterialBanner(
      MaterialBanner(
        key: const ValueKey('adhan_playing_banner'),
        backgroundColor: AppColors.primary,
        leading: const Icon(Icons.mosque_rounded, color: AppColors.goldLight),
        content: Text(
          'يُرفع الآن: $title',
          textDirection: TextDirection.rtl,
          style: AppTypography.cairo(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => QuranAudioService().stopAdhan(),
            icon: const Icon(Icons.stop_circle_rounded, color: AppColors.goldLight),
            label: Text(
              'إيقاف الأذان',
              style: AppTypography.cairo(color: AppColors.goldLight),
            ),
          ),
        ],
      ),
    );
  }

  /// Downloads keep running after their screen closes, so their outcome is
  /// reported here, on whichever screen is open.
  void _onDownloadFinished() {
    final result = AudioDownloadManager.instance.lastResult.value;
    final messenger = _messengerKey.currentState;
    if (result == null || messenger == null || result.cancelled) return;
    final failed = result.hasFailures;
    final message = failed
        ? (result.job.kind == AudioDownloadKind.mujawwad
            ? 'تعذّر تنزيل «${result.job.label}». تحقق من اتصالك ثم أعد المحاولة.'
            : 'تعذّر تنزيل ${ArabicUtils.toArabicDigits(result.failed)} من آيات «${result.job.label}». تحقق من اتصالك ثم أعد المحاولة.')
        : 'اكتمل تنزيل «${result.job.label}» ✓ ويمكنك الاستماع إليها دون إنترنت.';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textDirection: TextDirection.rtl,
            style: AppTypography.cairo(color: Colors.white),
          ),
          backgroundColor: failed ? AppColors.warning : AppColors.success,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: failed ? 8 : 4),
          action: failed
              ? SnackBarAction(
                  label: 'إعادة المحاولة',
                  textColor: Colors.white,
                  onPressed: () =>
                      AudioDownloadManager.instance.retry(result.job),
                )
              : null,
        ),
      );
  }

  /// Audio fails from anywhere (reader, home radio card, mini player), so the
  /// message is shown on whichever screen is open.
  void _onPlaybackError() {
    final error = QuranAudioService().playbackError.value;
    final messenger = _messengerKey.currentState;
    if (error == null || messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            error.message,
            textDirection: TextDirection.rtl,
            style: AppTypography.cairo(color: Colors.white),
          ),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ),
      );
  }

  void _updateTheme(bool isDark) {
    setState(() {
      _isDark = isDark;
    });
    DesktopWindowService.setDarkMode(isDark);
  }

  Future<void> _toggleThemeFromBar() async {
    final newDark = !_isDark;
    final storage = await StorageService.getInstance();
    await storage.setDarkMode(newDark);
    if (!mounted) return;
    _updateTheme(newDark);
  }

  Future<void> _pushFromTitleBar(String routeId, WidgetBuilder builder) async {
    final nav = _navigatorKey.currentState;
    if (nav == null ||
        _modalObserver.hasPopup ||
        _openDesktopRoutes.contains(routeId)) {
      return;
    }
    _openDesktopRoutes.add(routeId);
    try {
      await nav.push(MaterialPageRoute(builder: builder));
    } finally {
      _openDesktopRoutes.remove(routeId);
      DesktopWindowService.notifyNavigationReturn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final overlayStyle = _isDark
        ? const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: AppColors.darkSurface,
            systemNavigationBarDividerColor: Color(0xFF223E35),
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: AppColors.parchment,
            systemNavigationBarDividerColor: Color(0xFFE2D9C8),
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      navigatorObservers: [_modalObserver],
      title: 'سَكِينة - القرآن الكريم والأذكار',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: _isDark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('ar', 'SA'),
      supportedLocales: const [
        Locale('ar', 'SA'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        final inner = child ?? const SizedBox.shrink();
        if (!DesktopWindowService.supportsCustomTitleBar) {
          return inner;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: DesktopTitleBar.barHeight),
              child: inner,
            ),
            Positioned.fill(
              child: Overlay(
                initialEntries: [
                  OverlayEntry(
                    builder: (_) => Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        type: MaterialType.transparency,
                        child: DesktopTitleBar(
                          onToggleTheme: _toggleThemeFromBar,
                          onOpenKhatmah: () => _pushFromTitleBar(
                            'khatmah',
                            (_) => const KhatmahScreen(),
                          ),
                          onOpenSettings: () => _pushFromTitleBar(
                            'settings',
                            (_) => SettingsScreen(
                              onThemeChanged: _updateTheme,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: HomeScreen(
          onThemeChanged: _updateTheme,
        ),
      ),
      ),
    );
  }
}
